import Alamofire
import Foundation
import Synchronization
import Testing
@testable import HelioKit

private class PostActionsProtocol: URLProtocol, @unchecked Sendable {
  static let requests = Mutex<[URLRequest]>([])
  static let body = Mutex(#"{"json":{"errors":[]}}"#)

  override class func canInit(with request: URLRequest) -> Bool {
    true
  }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest {
    request
  }

  override func startLoading() {
    var recorded = request
    if let stream = request.httpBodyStream {
      stream.open()
      var data = Data()
      var buffer = [UInt8](repeating: 0, count: 4096)
      while stream.hasBytesAvailable {
        let read = stream.read(&buffer, maxLength: buffer.count)
        guard read > 0 else { break }
        data.append(buffer, count: read)
      }
      stream.close()
      recorded.httpBody = data
    }
    Self.requests.withLock { $0.append(recorded) }
    let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(Self.body.withLock { $0 }.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}
}

@Suite(.serialized)
struct PostActionsTests {
  private let credential = RedditCredential(apiAppID: "placeholder-client-id", accessToken: "placeholder-access-token", refreshToken: "placeholder-grant", expiration: 3600, lastRefresh: Date(), userName: "placeholder")

  private func api(body: String = #"{"json":{"errors":[]}}"#) -> RedditAPI {
    PostActionsProtocol.requests.withLock { $0 = [] }
    PostActionsProtocol.body.withLock { $0 = body }
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [PostActionsProtocol.self]
    let credential = credential
    return RedditAPI(session: Session(configuration: configuration), currentAccount: { credential })
  }

  private func lastRequest() throws -> (path: String?, form: String) {
    let request = try #require(PostActionsProtocol.requests.withLock { $0 }.last)
    return (request.url?.path, String(bytes: request.httpBody ?? Data(), encoding: .utf8) ?? "")
  }

  @Test func hidesAndUnhidesPosts() async throws {
    let api = api()
    #expect(await api.setHidden(true, fullname: "t3_abc", altCredential: credential))
    #expect(try lastRequest().path == "/api/hide")
    #expect(try lastRequest().form.contains("id=t3_abc"))
    #expect(await api.setHidden(false, fullname: "t3_abc", altCredential: credential))
    #expect(try lastRequest().path == "/api/unhide")
  }

  @Test func reportsWithTheChosenReason() async throws {
    let api = api()
    let result = await api.report("t3_abc", reason: "Spam", subreddit: "swift", altCredential: credential)
    #expect(result == .sent)
    let request = try lastRequest()
    #expect(request.path == "/api/report")
    #expect(request.form.contains("thing_id=t3_abc"))
    #expect(request.form.contains("reason=Spam"))
  }

  @Test func surfacesReportRejections() async {
    let api = api(body: #"{"json":{"errors":[["RATELIMIT","you are doing that too much","ratelimit"]]}}"#)
    #expect(await api.report("t3_abc", reason: "Spam", subreddit: nil, altCredential: credential) == .rejected("you are doing that too much"))
  }

  @Test func blocksAndCrossposts() async throws {
    let api = api(body: #"{"json":{"errors":[],"data":{"id":"t3_new","url":"https://www.reddit.com/r/swift/comments/new/"}}}"#)
    #expect(await api.blockUser("spammer", altCredential: credential))
    #expect(try lastRequest().path == "/api/block_user")
    let result = await api.crosspost("t3_abc", to: "swift", title: " Look ", nsfw: false, spoiler: false, altCredential: credential)
    #expect(result == .posted(id: "t3_new", url: URL(string: "https://www.reddit.com/r/swift/comments/new/")))
    let request = try lastRequest()
    #expect(request.path == "/api/submit")
    #expect(request.form.contains("kind=crosspost"))
    #expect(request.form.contains("crosspost_fullname=t3_abc"))
    #expect(request.form.contains("title=Look"))
  }

  @Test func feedsDropHiddenPostsAndBlockedAuthors() {
    let hidden = PostData.fixture(id: "a")
    let visibility = PostVisibility(hiddenPostIDs: [hidden.name], blockedAuthors: ["spammer"])
    #expect(visibility.hides(hidden))
    #expect(visibility.hides(PostData.fixture(id: "b", author: "Spammer")))
    #expect(!visibility.hides(PostData.fixture(id: "c")))
  }
}
