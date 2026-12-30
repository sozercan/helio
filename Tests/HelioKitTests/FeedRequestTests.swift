import Alamofire
import Foundation
import Synchronization
import Testing
@testable import HelioKit

private class FeedRequestProtocol: URLProtocol, @unchecked Sendable {
  static let requests = Mutex<[URLRequest]>([])

  override class func canInit(with request: URLRequest) -> Bool {
    true
  }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest {
    request
  }

  override func startLoading() {
    Self.requests.withLock { $0.append(request) }
    let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(#"{"kind":"Listing","data":{"children":[],"after":null}}"#.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}
}

@Suite(.serialized)
struct FeedRequestTests {
  private func account(_ name: String?) -> RedditCredential {
    RedditCredential(apiAppID: "placeholder-client-id", accessToken: "placeholder-\(name ?? "unknown")-access-token", refreshToken: "placeholder-grant", expiration: 3600, lastRefresh: Date(), userName: name)
  }

  private func session() -> Session {
    FeedRequestProtocol.requests.withLock { $0 = [] }
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [FeedRequestProtocol.self]
    return Session(configuration: configuration)
  }

  @Test func savedUsesOneAccountForItsURLAndAuthorization() async throws {
    let first = account("placeholder_first")
    let api = RedditAPI(session: session())
    let result = await api.fetchSubPosts(.saved, limit: 15, account: first)
    #expect(result.value != nil)
    let requests = FeedRequestProtocol.requests.withLock { $0 }
    let request = try #require(requests.first)
    #expect(requests.count == 1)
    #expect(request.url?.path == "/user/placeholder_first/saved/best.json")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer placeholder-placeholder_first-access-token")
  }

  @Test(arguments: [nil, ""] as [String?]) func savedWithoutAUsernameFailsWithoutRequestingHome(name: String?) async {
    let credential = account(name)
    let api = RedditAPI(session: session())
    let feed = await api.fetchSubPosts(.saved, account: credential)
    #expect(feed.value == nil)
    let requests = FeedRequestProtocol.requests.withLock { $0 }
    #expect(requests.isEmpty)
  }

  @MainActor
  @Test func aMigratedAccountCanLoadSavedAfterItsProfileBackfillsTheName() async throws {
    let credential = account(nil)
    let manager = RedditCredentialsManager(credentials: [credential])
    let data = try JSONDecoder().decode(UserData.self, from: Data(#"{"id":"placeholder_migrated","name":"placeholder_migrated"}"#.utf8))
    let profile = SelectedAccountProfile(currentAccount: { manager.selectedCredential }, fetch: { _ in data }, confirmUser: { manager.confirmUser($0, for: $1) })
    await profile.refresh()
    let api = RedditAPI(session: session())
    let result = try await api.fetchSubPosts(.saved, account: #require(manager.selectedCredential))
    #expect(result.value != nil)
    let requests = FeedRequestProtocol.requests.withLock { $0 }
    let request = try #require(requests.first)
    #expect(request.url?.path == "/user/placeholder_migrated/saved/best.json")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer placeholder-unknown-access-token")
    #expect(manager.selectedCredential?.authorizationID == credential.authorizationID)
  }

  @Test func everyFeedEndpointUsesItsExplicitLimit() async throws {
    let credential = account(nil)
    let api = RedditAPI(session: session())
    _ = await api.fetchSubPosts(.home, limit: 15, account: credential)
    _ = await api.fetchMultiPosts(path: "/user/placeholder/m/example", limit: 15, account: credential)
    _ = await api.fetchUserOverview("placeholder", limit: 15, account: credential)
    _ = await api.searchInSubreddit(.subreddit("example"), RedditAPI.AdvancedPostsSearch(query: FeedQuery(), sort: .relevance(.all), limit: 15), account: credential)
    let requests = FeedRequestProtocol.requests.withLock { $0 }
    #expect(requests.count == 4)
    for request in requests {
      let url = try #require(request.url)
      let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
      #expect(query?.first(where: { $0.name == "limit" })?.value == "15")
    }
    #expect(requests.first?.url?.path == "/best.json")
  }

  @Test(arguments: [
    (Feed.home, "/best.json"), (.popular, "/r/popular/best.json"), (.all, "/r/all/best.json"),
    (.subreddit("home"), "/r/home/best.json"), (Feed(named: "All"), "/r/all/best.json"), (Feed(named: "one+two"), "/r/one+two/best.json"),
  ]) func aSubredditNamedLikeAFeedLoadsTheSubreddit(feed: Feed, path: String) async {
    let credential = account(nil)
    let api = RedditAPI(session: session())
    _ = await api.fetchSubPosts(feed, limit: 15, account: credential)
    let requests = FeedRequestProtocol.requests.withLock { $0 }
    #expect(requests.map(\.url?.path) == [path])
  }

  @Test func readEndpointsAskForUnescapedTextOnce() async throws {
    let credential = account(nil)
    let api = RedditAPI(session: session())
    _ = await api.fetchSubPosts(.home, limit: 15, account: credential)
    _ = await api.fetchMultiPosts(path: "/user/placeholder/m/example", limit: 15, account: credential)
    _ = await api.fetchUserOverview("placeholder", limit: 15, account: credential)
    _ = await api.searchInSubreddit(.subreddit("example"), RedditAPI.AdvancedPostsSearch(query: FeedQuery(text: "cats & dogs", flair: "A & B"), sort: .relevance(.all), limit: 15), account: credential)
    let name = try #require(SubredditName("example"))
    _ = await api.fetchSub(name, account: credential)
    _ = await api.fetchSubRules(name, account: credential)
    _ = await api.getFlairs("example", account: credential)
    _ = await api.fetchWikiPage("example", account: credential)
    let requests = FeedRequestProtocol.requests.withLock { $0 }
    #expect(requests.count == 8)
    for request in requests {
      let url = try #require(request.url)
      let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
      #expect(query?.filter { $0.name == "raw_json" }.map(\.value) == ["1"], "\(url)")
    }
  }
}

extension FeedRequestTests {
  @Test func everyFeedEndpointSendsTheGivenAccount() async {
    let first = account("placeholder_first")
    let api = RedditAPI(session: session())
    _ = await api.fetchSubPosts(.home, limit: 15, account: first)
    _ = await api.fetchMultiPosts(path: "/user/placeholder_first/m/example", limit: 15, account: first)
    _ = await api.fetchUserOverview("placeholder_first", limit: 15, account: first)
    _ = await api.fetchInbox(limit: 15, account: first)
    _ = await api.searchInSubreddit(.subreddit("example"), RedditAPI.AdvancedPostsSearch(query: FeedQuery(), sort: .relevance(.all), limit: 15), account: first)
    let requests = FeedRequestProtocol.requests.withLock { $0 }
    #expect(requests.count == 5)
    for request in requests {
      #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer placeholder-placeholder_first-access-token")
    }
  }
}

struct MultiSortCase: Sendable {
  let sort: SubListingSortOption
  let path: String
  var range: String?
}

extension FeedRequestTests {
  @Test(arguments: [
    MultiSortCase(sort: .best, path: "/user/placeholder/m/example.json"),
    MultiSortCase(sort: .hot, path: "/user/placeholder/m/example/hot.json"),
    MultiSortCase(sort: .new, path: "/user/placeholder/m/example/new.json"),
    MultiSortCase(sort: .rising, path: "/user/placeholder/m/example/rising.json"),
    MultiSortCase(sort: .controversial(.month), path: "/user/placeholder/m/example/controversial.json", range: "month"),
    MultiSortCase(sort: .top(.week), path: "/user/placeholder/m/example/top.json", range: "week"),
  ])
  func multiFeedsRequestTheChosenSort(_ sortCase: MultiSortCase) async throws {
    let credential = account("placeholder")
    let api = RedditAPI(session: session())
    for multiPath in ["/user/placeholder/m/example", "/user/placeholder/m/example/"] {
      FeedRequestProtocol.requests.withLock { $0 = [] }
      _ = await api.fetchMultiPosts(path: multiPath, sort: sortCase.sort, limit: 15, account: credential)
      let request = try #require(FeedRequestProtocol.requests.withLock { $0 }.first)
      let url = try #require(request.url)
      let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
      #expect(url.path == sortCase.path)
      #expect(query?.first(where: { $0.name == "t" })?.value == sortCase.range)
      #expect(query?.first(where: { $0.name == "limit" })?.value == "15")
    }
  }
}
