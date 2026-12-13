import Alamofire
import Foundation
import Synchronization
import Testing
@testable import HelioKit

private class PostActionsProtocol: URLProtocol, @unchecked Sendable {
  static let requests = Mutex<[URLRequest]>([])
  static let body = Mutex(#"{"json":{"errors":[]}}"#)
  static let status = Mutex(200)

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
    let response = HTTPURLResponse(url: request.url!, statusCode: Self.status.withLock { $0 }, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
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
    PostActionsProtocol.status.withLock { $0 = 200 }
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

  @Test func reportsBlockRejections() async {
    let api = api(body: #"{"json":{"errors":[["USER_DOESNT_EXIST","that user doesn't exist","name"]]}}"#)
    #expect(await !api.blockUser("nobody", altCredential: credential))
  }

  @MainActor
  @Test func keepsHiddenStatePerAccountAndHonorsUnhide() throws {
    let first = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant-a")
    let second = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant-b")
    var selected = first
    let hidden = HiddenContent(currentAuthorization: { selected.authorizationID }, blockedAuthors: [:], saveBlockedAuthors: { _ in })
    let firstAuth = try #require(first.authorizationID)
    hidden.setHidden(true, fullname: "t3_a", for: firstAuth)
    hidden.blocked("Spammer", for: firstAuth)
    #expect(hidden.snapshot.postIDs == ["t3_a"])
    #expect(hidden.snapshot.authors == ["spammer"])
    selected = second
    #expect(hidden.snapshot == HiddenContent.Snapshot())
    selected = first
    hidden.setHidden(false, fullname: "t3_a", for: firstAuth)
    #expect(hidden.override(for: "t3_a") == false)
    #expect(hidden.snapshot.postIDs.isEmpty)
  }

  @MainActor
  @Test func remembersBlockedUsersAcrossLaunchesUntilTheAccountIsRemoved() throws {
    let account = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant-a")
    let auth = try #require(account.authorizationID)
    var saved: [String: Set<String>] = [:]
    let hidden = HiddenContent(currentAuthorization: { auth }, blockedAuthors: [:], saveBlockedAuthors: { saved = $0 })
    hidden.blocked("Spammer", for: auth)

    let relaunched = HiddenContent(currentAuthorization: { auth }, blockedAuthors: saved, saveBlockedAuthors: { saved = $0 })
    #expect(relaunched.isBlocked("spammer"))
    #expect(relaunched.isBlocked("SPAMMER"))
    #expect(!relaunched.isBlocked("someone"))
    #expect(!relaunched.isBlocked(nil))

    relaunched.forgetBlocks(for: account.id)
    #expect(saved.isEmpty)
    #expect(!relaunched.isBlocked("spammer"))
  }

  @Test func sendsResourceCreatingRequestsOnlyOnce() async {
    let api = api()
    PostActionsProtocol.status.withLock { $0 = 503 }
    _ = await api.crosspost("t3_abc", to: "swift", title: "Look", nsfw: false, spoiler: false, altCredential: credential)
    #expect(PostActionsProtocol.requests.withLock { $0 }.count == 1)
    PostActionsProtocol.requests.withLock { $0 = [] }
    _ = await api.submit(RedditAPI.Submission(subreddit: "swift", kind: .text, title: "Hi"), altCredential: credential)
    #expect(PostActionsProtocol.requests.withLock { $0 }.count == 1)
  }

  @MainActor
  @Test func ignoresAHideWhileOneIsPending() throws {
    let hidden = HiddenContent(currentAuthorization: { nil })
    let auth = try #require(credential.authorizationID)
    #expect(hidden.begin("t3_a", for: auth))
    #expect(!hidden.begin("t3_a", for: auth))
    hidden.end("t3_a", for: auth)
    #expect(hidden.begin("t3_a", for: auth))
  }

  @Test func treatsACrosspostWithoutAPostAsUnconfirmed() async {
    let api = api(body: #"{"json":{"errors":[]}}"#)
    #expect(await api.crosspost("t3_abc", to: "swift", title: "Look", nsfw: false, spoiler: false, altCredential: credential) == .failed)
  }

  @MainActor
  @Test func theHiddenTabDropsPostsUnhiddenThere() async throws {
    let auth = try #require(credential.authorizationID)
    let hidden = HiddenContent(currentAuthorization: { auth })
    hidden.setHidden(false, fullname: "t3_a", for: auth)
    let credential = credential
    func entity(_ id: String) -> RedditEntityType {
      let post = Post(id: id)
      post.data = PostData.fixture(id: id)
      return .post(post)
    }
    let manager = FeedItemsManager<SubListingSortOption>(
      sorting: nil,
      hiddenContent: { hidden.snapshot },
      moderationApplies: { false },
      hidesUnhidden: { true },
      currentCredential: { credential },
      fetchFn: { _, _, _, _, _ in ([entity("a"), entity("b")], nil) },
    )
    await manager.reload()
    #expect(manager.entities.count == 1)
  }
}
