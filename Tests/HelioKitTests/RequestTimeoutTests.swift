import Alamofire
import Foundation
import Synchronization
import Testing
@testable import HelioKit

private class TimeoutProtocol: URLProtocol, @unchecked Sendable {
  enum Answer {
    case failure(URLError.Code), json(String)
  }

  static let requests = Mutex<[URLRequest]>([])
  static let answers = Mutex<[Answer]>([])

  static var timeouts: [TimeInterval] {
    requests.withLock { $0.map(\.timeoutInterval) }
  }

  override class func canInit(with _: URLRequest) -> Bool {
    true
  }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest {
    request
  }

  override func startLoading() {
    Self.requests.withLock { $0.append(request) }
    switch Self.answers.withLock({ $0.count > 1 ? $0.removeFirst() : $0.first }) ?? .failure(.timedOut) {
    case let .failure(code):
      client?.urlProtocol(self, didFailWithError: URLError(code))
    case let .json(body):
      let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
      client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: Data(body.utf8))
      client?.urlProtocolDidFinishLoading(self)
    }
  }

  override func stopLoading() {}
}

@Suite(.serialized)
struct RequestTimeoutTests {
  struct Read: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let send: @Sendable (RedditAPI, RedditCredential) async -> Void

    init(_ name: String, send: @escaping @Sendable (RedditAPI, RedditCredential) async -> Void) {
      testDescription = name
      self.send = send
    }
  }

  static let reads = [
    Read("feed") { _ = await $0.fetchSubPosts(.home, limit: 15, account: $1) },
    Read("comments") { _ = await $0.fetchPost(subreddit: "example", postID: "abc", account: $1) },
    Read("more comments") { _ = await $0.fetchMoreReplies(comments: ["c1"], moreID: "m1", postFullname: "t3_abc", account: $1) },
    Read("profile") { _ = await $0.fetchUserOverview("placeholder", limit: 15, account: $1) },
    Read("inbox") { _ = await $0.fetchInbox(limit: 15, account: $1) },
    Read("search") { _ = await $0.searchInSubreddit(.subreddit("example"), RedditAPI.AdvancedPostsSearch(query: FeedQuery(text: "cats"), sort: .relevance(.all)), account: $1) },
    Read("subscriptions") { _ = await $0.fetchAllSubs(account: $1) },
  ]

  private let apiKey = RedditCredential(apiAppID: "placeholder-client-id", accessToken: "placeholder-access-token", refreshToken: "placeholder-grant", userName: "placeholder_user")
  private let web = RedditCredential.web("reddit_session=placeholder-cookie", accessToken: .init(token: "placeholder-bearer-token", expiration: 3600, lastRefresh: Date()), userName: "placeholder_user")
  private let emptyListing = #"{"kind":"Listing","data":{"children":[],"after":null}}"#

  private func api(_ answers: TimeoutProtocol.Answer...) -> RedditAPI {
    TimeoutProtocol.requests.withLock { $0 = [] }
    TimeoutProtocol.answers.withLock { $0 = answers }
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [TimeoutProtocol.self]
    return RedditAPI(session: Session(configuration: configuration), routeHealth: WebSessionRouteHealth())
  }

  @Test(arguments: reads, [false, true]) func aReadThatTimesOutGetsOneShortSecondTry(read: Read, webSession: Bool) async {
    await read.send(api(.failure(.timedOut)), webSession ? web : apiKey)
    #expect(TimeoutProtocol.timeouts == [60, 15])
  }

  @Test func forYouGetsOneShortSecondTry() async {
    let result = await api(.failure(.timedOut)).fetchForYouPosts(account: web)
    #expect(result.failure == .network(.timedOut))
    #expect(TimeoutProtocol.timeouts == [60, 15])
  }

  @Test func theSecondTryCanLoad() async {
    let result = await api(.failure(.timedOut), .json(emptyListing)).fetchSubPosts(.home, limit: 15, account: apiKey)
    #expect(result.value != nil)
    #expect(TimeoutProtocol.timeouts == [60, 15])
  }

  @Test func droppedConnectionsKeepTheirRetriesAndTimeLimit() async {
    let result = await api(.failure(.networkConnectionLost)).fetchSubPosts(.home, limit: 15, account: apiKey)
    #expect(result.failure == .network(.networkConnectionLost))
    #expect(TimeoutProtocol.timeouts == [60, 60, 60])
  }

  @Test func aTimeoutAfterADroppedConnectionStillGetsASecondTry() async {
    _ = await api(.failure(.networkConnectionLost), .failure(.timedOut)).fetchSubPosts(.home, limit: 15, account: apiKey)
    #expect(TimeoutProtocol.timeouts == [60, 60, 15])
  }

  @Test func changesAreSentAsBefore() async {
    _ = await api(.failure(.timedOut)).vote(.up, id: "t3_abc", account: apiKey)
    #expect(TimeoutProtocol.timeouts == [60, 60, 60])
    _ = await api(.failure(.timedOut)).newReply("Hello", "t3_abc", account: apiKey)
    #expect(TimeoutProtocol.timeouts == [60])
  }

  @Test func signingInWaitsAsLongAsBefore() async {
    #expect(await api(.failure(.timedOut)).fetchMe(account: apiKey, saveToken: false) == nil)
    #expect(TimeoutProtocol.timeouts == [60, 60, 60])
  }

  @Test func tokenRenewalKeepsAllItsTries() async {
    let tries = Mutex(0)
    let result: Result<String, RequestFailure> = await RedditAPI()._doRequest(account: nil) { _ in
      tries.withLock { $0 += 1 }
      return .failure(.network(.timedOut))
    }
    #expect(result.failure == .network(.timedOut))
    #expect(tries.withLock { $0 } == 3)
  }

  @Test func subscriptionsThatTimeOutPartwayAreNotAnAnswer() async {
    let firstPage = #"{"kind":"Listing","data":{"children":[],"after":"t5_next"}}"#
    let result = await api(.json(firstPage), .failure(.timedOut)).fetchAllSubs(account: apiKey)
    #expect(result.failure == .network(.timedOut))
    #expect(TimeoutProtocol.timeouts == [60, 60, 15])
  }
}
