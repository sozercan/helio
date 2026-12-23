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
    return RedditAPI(session: Session(configuration: configuration))
  }

  private func lastRequest() throws -> (path: String?, form: String) {
    let request = try #require(PostActionsProtocol.requests.withLock { $0 }.last)
    return (request.url?.path, String(bytes: request.httpBody ?? Data(), encoding: .utf8) ?? "")
  }

  @Test func hidesAndUnhidesPosts() async throws {
    let api = api()
    #expect(await api.setHidden(true, fullname: "t3_abc", account: credential))
    #expect(try lastRequest().path == "/api/hide")
    #expect(try lastRequest().form.contains("id=t3_abc"))
    #expect(await api.setHidden(false, fullname: "t3_abc", account: credential))
    #expect(try lastRequest().path == "/api/unhide")
  }

  @Test func reportsWithTheChosenReason() async throws {
    let api = api()
    let result = await api.report("t3_abc", reason: "Spam", subreddit: "swift", account: credential)
    #expect(result == .sent)
    let request = try lastRequest()
    #expect(request.path == "/api/report")
    #expect(request.form.contains("thing_id=t3_abc"))
    #expect(request.form.contains("reason=Spam"))
  }

  @Test func surfacesReportRejections() async {
    let api = api(body: #"{"json":{"errors":[["RATELIMIT","you are doing that too much","ratelimit"]]}}"#)
    #expect(await api.report("t3_abc", reason: "Spam", subreddit: nil, account: credential) == .rejected("you are doing that too much"))
  }

  @Test func blocksAndCrossposts() async throws {
    let api = api(body: #"{"json":{"errors":[],"data":{"id":"t3_new","url":"https://www.reddit.com/r/swift/comments/new/"}}}"#)
    #expect(await api.blockUser("spammer", account: credential))
    #expect(try lastRequest().path == "/api/block_user")
    let result = await api.crosspost(.init(fullname: "t3_abc", subreddit: "swift", title: " Look "), account: credential)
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
    #expect(await !api.blockUser("nobody", account: credential))
  }

  @MainActor
  @Test func keepsHiddenStatePerAccountAndHonorsUnhide() throws {
    let first = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant-a")
    let second = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant-b")
    var selected = first
    let marks = ThingMarks(), post = ThingID(.post, "a")
    let hidden = HiddenContent(marks: marks, currentAuthorization: { selected.authorizationID }, blockedAuthors: [:], saveBlockedAuthors: { _ in })
    let firstAuth = try #require(first.authorizationID)
    marks.setHidden(true, post, for: firstAuth)
    hidden.blocked("Spammer", for: firstAuth)
    #expect(hidden.snapshot.postIDs == ["t3_a"])
    #expect(hidden.snapshot.authors == ["spammer"])
    selected = second
    #expect(hidden.snapshot == HiddenContent.Snapshot())
    selected = first
    marks.setHidden(false, post, for: firstAuth)
    #expect(marks.hidden(for: firstAuth) == [post: false])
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

    relaunched.forget(account.id)
    #expect(saved.isEmpty)
    #expect(!relaunched.isBlocked("spammer"))
  }

  @Test func sendsResourceCreatingRequestsOnlyOnce() async {
    let api = api()
    PostActionsProtocol.status.withLock { $0 = 503 }
    _ = await api.crosspost(.init(fullname: "t3_abc", subreddit: "swift", title: "Look"), account: credential)
    #expect(PostActionsProtocol.requests.withLock { $0 }.count == 1)
    PostActionsProtocol.requests.withLock { $0 = [] }
    _ = await api.submit(RedditAPI.Submission(subreddit: "swift", title: "Hi", body: .text("")), account: credential)
    #expect(PostActionsProtocol.requests.withLock { $0 }.count == 1)
  }

  @MainActor
  @Test func ignoresAHideWhileOneIsPending() throws {
    let marks = ThingMarks(), post = ThingID(.post, "a")
    let auth = try #require(credential.authorizationID)
    #expect(marks.beginHiding(post, for: auth))
    #expect(!marks.beginHiding(post, for: auth))
    marks.endHiding(post, for: auth)
    #expect(marks.beginHiding(post, for: auth))
  }

  @Test func everyActionGoesOutAsTheGivenAccount() async {
    let api = api()
    let other = RedditCredential(apiAppID: "placeholder-client-id", accessToken: "placeholder-other-token", refreshToken: "placeholder-other-grant", userName: "placeholder-other")
    for (account, token) in [(credential, "placeholder-access-token"), (other, "placeholder-other-token")] {
      PostActionsProtocol.requests.withLock { $0 = [] }
      _ = await api.report("t3_abc", reason: "Spam", subreddit: nil, account: account)
      _ = await api.crosspost(.init(fullname: "t3_abc", subreddit: "swift", title: "Look"), account: account)
      _ = await api.submit(RedditAPI.Submission(subreddit: "swift", title: "Hi", body: .text("")), account: account)
      _ = await api.fetchMoreReplies(comments: ["c1"], moreID: "m1", postFullname: "t3_abc", account: account)
      _ = await api.vote(.up, id: "t3_abc", account: account)
      _ = await api.save(true, id: "t3_abc", account: account)
      _ = await api.delete(fullname: "t1_abc", account: account)
      let sent = PostActionsProtocol.requests.withLock { $0 }
      #expect(Set(sent.compactMap { $0.url?.path }).count == 6)
      #expect(sent.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer \(token)" })
    }
  }

  @Test func sendsOnlyTheFieldsForTheKindOfPost() async throws {
    let api = api()
    func send(_ body: RedditAPI.Submission.Body) async throws -> String {
      _ = await api.submit(.init(subreddit: "swift", title: "Hi", body: body), account: credential)
      return try lastRequest().form
    }
    let text = try await send(.text("body"))
    #expect(text.contains("kind=self"))
    #expect(text.contains("&text=body"))
    #expect(!text.contains("&url="))
    let link = try await send(.link("https://example.com"))
    #expect(link.contains("kind=link"))
    #expect(link.contains("&url=https%3A//example.com"))
    #expect(!link.contains("&text="))
  }

  @Test func anImagePostGoesOutOnlyAfterItsUpload() async throws {
    let submission = RedditAPI.Submission(subreddit: "swift", title: "Hi", body: .image(Data("image".utf8)))
    #expect(await api().submit(submission, account: credential) == .uploadFailed)
    #expect(PostActionsProtocol.requests.withLock { $0 }.compactMap { $0.url?.path } == ["/api/media/asset.json"])

    let lease = #"{"args":{"action":"//reddit-uploaded-media.s3-accelerate.amazonaws.com","fields":[{"name":"key","value":"key"}]}}"#
    _ = await api(body: lease).submit(submission, account: credential)
    #expect(PostActionsProtocol.requests.withLock { $0 }.count == 3)
    let sent = try lastRequest()
    #expect(sent.path == "/api/submit")
    #expect(sent.form.contains("kind=image"))
    #expect(sent.form.contains("&url=https%3A//reddit-uploaded-media.s3-accelerate.amazonaws.com/key"))
  }

  @Test func anEmptyAnswerToAWriteIsASuccess() async {
    let api = api(body: "")
    #expect(await api.deleteMulti(path: "/user/placeholder/m/example", account: credential))
    #expect(await api.readAllMessages(account: credential))
    #expect(await api.save(true, id: "t3_abc", account: credential))
    #expect(PostActionsProtocol.requests.withLock { $0 }.count == 3)

    PostActionsProtocol.status.withLock { $0 = 403 }
    #expect(await !api.deleteMulti(path: "/user/placeholder/m/example", account: credential))
  }

  @Test func treatsACrosspostWithoutAPostAsUnconfirmed() async {
    let api = api(body: #"{"json":{"errors":[]}}"#)
    #expect(await api.crosspost(.init(fullname: "t3_abc", subreddit: "swift", title: "Look"), account: credential) == .failed)
  }

  @MainActor
  @Test func theHiddenTabDropsPostsUnhiddenThere() async throws {
    let auth = try #require(credential.authorizationID)
    let marks = ThingMarks()
    let hidden = HiddenContent(marks: marks, currentAuthorization: { auth })
    marks.setHidden(false, ThingID(.post, "a"), for: auth)
    let credential = credential
    func entity(_ id: String) -> RedditEntityType {
      let post = Post(id: id)
      post.data = PostData.fixture(id: id)
      return .post(post)
    }
    let manager = FeedItemsManager(
      sorting: nil,
      hiddenContent: { hidden.snapshot },
      moderationApplies: { false },
      hidesUnhidden: { true },
      currentCredential: { credential },
      fetchFn: { _, _, _, _, _ in .page([entity("a"), entity("b")], nil) },
    )
    await manager.reload()
    #expect(manager.entities.count == 1)
  }
}
