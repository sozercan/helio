import Alamofire
import Foundation
import Synchronization
import Testing
@testable import HelioKit

private class InboxRequestProtocol: URLProtocol, @unchecked Sendable {
  static let requests = Mutex<[URLRequest]>([])
  static let body = Mutex(#"{"kind":"Listing","data":{"children":[],"after":null}}"#)
  static let status = Mutex(200)

  override class func canInit(with request: URLRequest) -> Bool {
    true
  }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest {
    request
  }

  override func startLoading() {
    Self.requests.withLock { $0.append(request) }
    let response = HTTPURLResponse(url: request.url!, statusCode: Self.status.withLock { $0 }, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(Self.body.withLock { $0 }.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}
}

@Suite(.serialized)
struct InboxTests {
  private let credential = RedditCredential(apiAppID: "placeholder-client-id", accessToken: "placeholder-access-token", refreshToken: "placeholder-grant", expiration: 3600, lastRefresh: Date(), userName: "placeholder")

  private func api(body: String, status: Int = 200) -> RedditAPI {
    InboxRequestProtocol.status.withLock { $0 = status }
    InboxRequestProtocol.requests.withLock { $0 = [] }
    InboxRequestProtocol.body.withLock { $0 = body }
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [InboxRequestProtocol.self]
    let credential = credential
    return RedditAPI(session: Session(configuration: configuration))
  }

  @Test(arguments: InboxFolder.allCases)
  func requestsEachFolder(_ folder: InboxFolder) async throws {
    let api = api(body: #"{"kind":"Listing","data":{"children":[],"after":null}}"#)
    _ = await api.fetchInbox(folder: folder, limit: 10, account: credential)
    let request = try #require(InboxRequestProtocol.requests.withLock { $0 }.first)
    let query = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
    #expect(request.url?.path == "/message/\(folder.rawValue).json")
    #expect(query.first { $0.name == "mark" }?.value == (folder == .all || folder == .unread ? "true" : "false"))
  }

  @Test func reportsRedditsComposeError() async {
    let api = api(body: #"{"json":{"errors":[["USER_DOESNT_EXIST","that user doesn't exist","to"]]}}"#)
    let result = await api.composeMessage(to: "nobody", subject: "Hi", text: "Hello", account: credential)
    #expect(result == .rejected("that user doesn't exist"))
  }

  @Test func sendsAComposedMessage() async throws {
    let api = api(body: #"{"json":{"errors":[]}}"#)
    let result = await api.composeMessage(to: "someone", subject: "Hi", text: "Hello", account: credential)
    #expect(result == .sent)
    let request = try #require(InboxRequestProtocol.requests.withLock { $0 }.first)
    #expect(request.url?.path == "/api/compose")
    #expect(request.httpMethod == "POST")
  }

  @Test(arguments: ["{}", ""]) func marksEveryMessageRead(body: String) async throws {
    let api = api(body: body)
    #expect(await api.readAllMessages(account: credential))
    let request = try #require(InboxRequestProtocol.requests.withLock { $0 }.first)
    #expect(request.url?.path == "/api/read_all_messages")
    #expect(request.httpMethod == "POST")
  }

  @MainActor
  private func openTwiceQuickly(status: Int) async throws -> (message: Message, unreadCount: Int) {
    let credential = credential
    let api = api(body: "{}", status: status)
    let user = try JSONDecoder().decode(UserData.self, from: Data(#"{"id":"placeholder","name":"placeholder","inbox_count":4}"#.utf8))
    let profile = SelectedAccountProfile(currentAccount: { credential }, fetch: { _ in user }, confirmUser: { _, _ in })
    await profile.refresh()
    let message = try Message(data: JSONDecoder().decode(MessageData.self, from: Data(#"{"id":"abc","name":"t4_abc","new":true}"#.utf8)))
    let first = message.markReadIfNew(account: credential, api: api, profile: profile)
    let second = message.markReadIfNew(account: credential, api: api, profile: profile)
    try await #require(first).value
    try await #require(second).value
    return (message, profile.unreadCount)
  }

  @MainActor
  @Test func openingAMessageTwiceQuicklyReadsItOnce() async throws {
    let (message, unreadCount) = try await openTwiceQuickly(status: 200)
    #expect(InboxRequestProtocol.requests.withLock { $0 }.map(\.url?.path) == ["/api/read_message"])
    #expect(message.data?.new == false)
    #expect(unreadCount == 3)
  }

  @MainActor
  @Test func aFailedReadLeavesTheMessageAndCountUnread() async throws {
    let (message, unreadCount) = try await openTwiceQuickly(status: 500)
    let paths = InboxRequestProtocol.requests.withLock { $0 }.map(\.url?.path)
    #expect(!paths.isEmpty && paths.allSatisfy { $0 == "/api/read_message" })
    #expect(message.data?.new == true)
    #expect(unreadCount == 4)
  }

  @Test func cleansRecipientNames() {
    #expect(ComposeMessageSheet.cleanedRecipient(" u/Someone ") == "Someone")
    #expect(ComposeMessageSheet.cleanedRecipient("/u/other") == "other")
  }

  @MainActor
  @Test func clearsTheUnreadCountAfterReadingTheInbox() async throws {
    let credential = credential
    let data = try JSONDecoder().decode(UserData.self, from: Data(#"{"id":"placeholder","name":"placeholder","inbox_count":4}"#.utf8))
    let profile = SelectedAccountProfile(currentAccount: { credential }, fetch: { _ in data }, confirmUser: { _, _ in })
    await profile.refresh()
    #expect(profile.unreadCount == 4)
    profile.markInboxRead(for: nil)
    #expect(profile.unreadCount == 4)
    profile.markInboxRead(for: credential.authorizationID)
    #expect(profile.unreadCount == 0)
  }

  @MainActor
  @Test func aReadDuringAProfileLoadKeepsTheBadgeCleared() async throws {
    let credential = credential
    let data = try JSONDecoder().decode(UserData.self, from: Data(#"{"id":"placeholder","name":"placeholder","inbox_count":4}"#.utf8))
    var resume: CheckedContinuation<UserData?, Never>?
    let profile = SelectedAccountProfile(currentAccount: { credential }, fetch: { _ in
      await withCheckedContinuation { resume = $0 }
    }, confirmUser: { _, _ in })
    let load = profile.reload()
    while resume == nil {
      await Task.yield()
    }
    profile.markInboxRead(for: credential.authorizationID)
    resume?.resume(returning: data)
    await load?.value
    #expect(profile.unreadCount == 0)
  }

  @MainActor
  @Test func retriesAFailedProfileLoadOnForeground() async {
    let credential = credential
    var calls = 0
    let profile = SelectedAccountProfile(currentAccount: { credential }, fetch: { _ in
      calls += 1
      return nil
    }, confirmUser: { _, _ in })
    await profile.refresh()
    #expect(calls == 1)
    profile.reloadIfStale()
    await profile.refresh()
    #expect(calls == 2)
  }

  @MainActor
  @Test func reloadsALoadedProfileOnForegroundOnlyAfterFiveMinutes() async throws {
    let credential = credential
    let data = try JSONDecoder().decode(UserData.self, from: Data(#"{"id":"placeholder","name":"placeholder"}"#.utf8))
    var calls = 0
    let profile = SelectedAccountProfile(currentAccount: { credential }, fetch: { _ in
      calls += 1
      return data
    }, confirmUser: { _, _ in })
    await profile.refresh()
    #expect(calls == 1)
    profile.reloadIfStale(now: Date().addingTimeInterval(4 * 60))
    for _ in 0 ..< 20 {
      await Task.yield()
    }
    #expect(calls == 1)
    profile.reloadIfStale(now: Date().addingTimeInterval(5 * 60 + 1))
    for _ in 0 ..< 50 where calls < 2 {
      await Task.yield()
    }
    #expect(calls == 2)
  }

  @MainActor
  @Test func adjustsTheUnreadCountForTheLoadedAccountOnly() async throws {
    let credential = credential
    let data = try JSONDecoder().decode(UserData.self, from: Data(#"{"id":"placeholder","name":"placeholder","inbox_count":1}"#.utf8))
    let profile = SelectedAccountProfile(currentAccount: { credential }, fetch: { _ in data }, confirmUser: { _, _ in })
    await profile.refresh()
    profile.adjustUnread(by: -1, for: credential.authorizationID)
    profile.adjustUnread(by: -1, for: credential.authorizationID)
    #expect(profile.unreadCount == 0)
    profile.adjustUnread(by: 1, for: credential.authorizationID)
    #expect(profile.unreadCount == 1)
    profile.adjustUnread(by: 5, for: nil)
    #expect(profile.unreadCount == 1)
  }

  @MainActor
  @Test func aToggleDuringAProfileLoadKeepsItsCount() async throws {
    let credential = credential
    let first = try JSONDecoder().decode(UserData.self, from: Data(#"{"id":"placeholder","name":"placeholder","inbox_count":3}"#.utf8))
    var resume: CheckedContinuation<UserData?, Never>?
    var calls = 0
    let profile = SelectedAccountProfile(currentAccount: { credential }, fetch: { _ in
      calls += 1
      if calls == 1 {
        return first
      }
      return await withCheckedContinuation { resume = $0 }
    }, confirmUser: { _, _ in })
    await profile.refresh()
    profile.markInboxRead(for: credential.authorizationID)
    let load = profile.reload()
    while resume == nil {
      await Task.yield()
    }
    profile.adjustUnread(by: 1, for: credential.authorizationID)
    let afterRead = try JSONDecoder().decode(UserData.self, from: Data(#"{"id":"placeholder","name":"placeholder","inbox_count":0}"#.utf8))
    resume?.resume(returning: afterRead)
    await load?.value
    #expect(profile.unreadCount == 1)
  }

  @Test func reconcilesChangesMadeDuringALoadWithTheServerCount() {
    #expect(SelectedAccountProfile.reconcile(serverCount: 5, with: [.delta(1)]) == 6)
    #expect(SelectedAccountProfile.reconcile(serverCount: 5, with: [.readAll, .delta(1)]) == 1)
    #expect(SelectedAccountProfile.reconcile(serverCount: 0, with: [.delta(-1)]) == 0)
  }

  @MainActor
  @Test func aLoadThatOverlapsAToggleKeepsTheLocalCountAndRefetches() async throws {
    let credential = credential
    func user(_ count: Int) throws -> UserData {
      try JSONDecoder().decode(UserData.self, from: Data(#"{"id":"placeholder","name":"placeholder","inbox_count":\#(count)}"#.utf8))
    }
    var resume: CheckedContinuation<UserData?, Never>?
    var calls = 0
    let afterToggle = try user(5)
    let initial = try user(4)
    let profile = SelectedAccountProfile(currentAccount: { credential }, fetch: { _ in
      calls += 1
      if calls == 1 {
        return initial
      }
      if calls == 2 {
        return await withCheckedContinuation { resume = $0 }
      }
      return afterToggle
    }, confirmUser: { _, _ in })
    await profile.refresh()
    let load = profile.reload()
    while resume == nil {
      await Task.yield()
    }
    profile.adjustUnread(by: 1, for: credential.authorizationID)
    resume?.resume(returning: afterToggle)
    await load?.value
    #expect(profile.unreadCount == 5)
    while calls < 3 {
      await Task.yield()
    }
    await profile.refresh()
    #expect(profile.unreadCount == 5)
  }
}
