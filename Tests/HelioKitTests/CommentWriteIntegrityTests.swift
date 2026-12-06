import Alamofire
import Foundation
import Synchronization
import Testing
@testable import HelioKit

private class CommentWriteTestProtocol: URLProtocol, @unchecked Sendable {
  struct Stub: Sendable {
    var statusCode: Int
    var body: Data
    var error: URLError?
  }

  static let requests = Mutex<[URLRequest]>([])
  static let stub = Mutex<Stub>(Stub(statusCode: 200, body: Data()))

  override class func canInit(with _: URLRequest) -> Bool {
    true
  }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest {
    request
  }

  override func startLoading() {
    Self.requests.withLock { $0.append(request) }
    let current = Self.stub.withLock { $0 }
    if let error = current.error {
      client?.urlProtocol(self, didFailWithError: error)
      return
    }
    let response = HTTPURLResponse(
      url: request.url!,
      statusCode: current.statusCode,
      httpVersion: nil,
      headerFields: ["Content-Type": "application/json"],
    )!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: current.body)
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}
}

@Suite(.serialized)
struct CommentWriteIntegrityTests {
  private func makeAPI(stub: CommentWriteTestProtocol.Stub) -> (RedditAPI, RedditCredential) {
    CommentWriteTestProtocol.requests.withLock { $0 = [] }
    CommentWriteTestProtocol.stub.withLock { $0 = stub }
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [CommentWriteTestProtocol.self]
    let credential = RedditCredential(
      apiAppID: "placeholder-client-id",
      accessToken: "placeholder-access-token",
      refreshToken: "placeholder-grant",
      expiration: 3600,
      lastRefresh: Date(),
      userName: "placeholder_user",
    )
    let api = RedditAPI(session: Session(configuration: configuration), currentAccount: { credential })
    return (api, credential)
  }

  @Test func replyParsesServerCommentAndFullname() async {
    let payload = """
    {
      "json": {
        "errors": [],
        "data": {
          "things": [
            {
              "kind": "t1",
              "data": {
                "id": "abc123",
                "name": "t1_abc123",
                "author": "placeholder_user",
                "body": "Hello world",
                "parent_id": "t3_post1",
                "subreddit": "test"
              }
            }
          ]
        }
      }
    }
    """
    let (api, credential) = makeAPI(stub: .init(statusCode: 200, body: Data(payload.utf8)))
    let result = await api.newReply("Hello world", "t3_post1", altCredential: credential)
    guard case let .submitted(comment) = result else {
      Issue.record("Expected .submitted, got \(result)")
      return
    }
    #expect(comment?.id == "abc123")
    #expect(comment?.name == "t1_abc123")
    #expect(comment?.body == "Hello world")
    #expect(CommentWriteTestProtocol.requests.withLock(\.count) == 1)
  }

  @Test func replyRejectsHTTP200JSONErrors() async {
    let payload = """
    {
      "json": {
        "errors": [
          ["THREAD_LOCKED", "This thread is locked", "parent"]
        ]
      }
    }
    """
    let (api, credential) = makeAPI(stub: .init(statusCode: 200, body: Data(payload.utf8)))
    let result = await api.newReply("Blocked reply", "t3_post1", altCredential: credential)
    #expect(result == .rejected("This thread is locked"))
    #expect(CommentWriteTestProtocol.requests.withLock(\.count) == 1)
  }

  @Test func editRejectsHTTP200JSONErrors() async {
    let payload = """
    {
      "json": {
        "errors": [
          ["TOO_OLD", "That comment is too old to edit", "thing_id"]
        ]
      }
    }
    """
    let (api, credential) = makeAPI(stub: .init(statusCode: 200, body: Data(payload.utf8)))
    let result = await api.edit(fullname: "t1_abc123", newText: "Updated", altCredential: credential)
    #expect(result == .rejected("That comment is too old to edit"))
    #expect(CommentWriteTestProtocol.requests.withLock(\.count) == 1)
  }

  @Test func replyDoesNotRetryOnTimeoutOrServerError() async {
    let (timeoutAPI, timeoutCredential) = makeAPI(stub: .init(statusCode: 0, body: Data(), error: URLError(.timedOut)))
    let timeoutResult = await timeoutAPI.newReply("Hello", "t3_post1", altCredential: timeoutCredential)
    #expect(timeoutResult == .failed)
    #expect(CommentWriteTestProtocol.requests.withLock(\.count) == 1)

    let (serverErrorAPI, serverErrorCredential) = makeAPI(stub: .init(statusCode: 503, body: Data()))
    let serverResult = await serverErrorAPI.newReply("Hello", "t3_post1", altCredential: serverErrorCredential)
    #expect(serverResult == .failed)
    #expect(CommentWriteTestProtocol.requests.withLock(\.count) == 1)
  }

  @Test func editDoesNotRetryOnTimeout() async {
    let (api, credential) = makeAPI(stub: .init(statusCode: 0, body: Data(), error: URLError(.timedOut)))
    let result = await api.edit(fullname: "t1_abc123", newText: "Updated", altCredential: credential)
    #expect(result == .failed)
    #expect(CommentWriteTestProtocol.requests.withLock(\.count) == 1)
  }

  @Test func replyAndEditFailWhenResponseLacksConfirmedComment() async {
    let emptyObject = Data("{}".utf8)
    let emptyThings = Data(#"{"json":{"errors":[],"data":{"things":[]}}}"#.utf8)

    let (api1, cred1) = makeAPI(stub: .init(statusCode: 200, body: emptyObject))
    #expect(await api1.newReply("Hi", "t3_post1", altCredential: cred1) == .failed)

    let (api2, cred2) = makeAPI(stub: .init(statusCode: 200, body: emptyThings))
    #expect(await api2.newReply("Hi", "t3_post1", altCredential: cred2) == .failed)

    let (api3, cred3) = makeAPI(stub: .init(statusCode: 200, body: emptyThings))
    #expect(await api3.edit(fullname: "t1_abc123", newText: "Updated", altCredential: cred3) == .failed)
  }

  @Test func stringDoRequestForwardsAttemptWithoutRetrying() async {
    let (api, credential) = makeAPI(stub: .init(statusCode: 503, body: Data()))
    let result = await api.doRequest(
      "\(RedditAPI.redditApiURLBase)/api/comment",
      method: .post,
      params: RedditAPI.NewReplyPayload(text: "Hello", thing_id: "t3_post1"),
      altCredential: credential,
      attempt: RedditAPI.withoutTransientRetries,
    )
    if case .success = result {
      Issue.record("Expected failure on 503")
    }
    #expect(CommentWriteTestProtocol.requests.withLock(\.count) == 1)
  }
}
