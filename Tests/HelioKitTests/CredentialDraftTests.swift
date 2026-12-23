import Defaults
import Foundation
import Testing
@testable import HelioKit

@MainActor
@Suite(.serialized)
struct CredentialDraftTests {
  private let app = RedditCredential.APIApp(id: "placeholder-client-id", secret: "placeholder-client-secret")

  private func apiAccount(_ grant: String = "placeholder-grant") -> RedditCredential {
    RedditCredential(apiAppID: app.id, apiAppSecret: app.secret, refreshToken: grant, userName: "placeholder-user")
  }

  private func webAccount() -> RedditCredential {
    .web("reddit_session=placeholder-session", userName: "placeholder-user")
  }

  private func withSelection(_ id: UUID?, _ operation: () throws -> Void) rethrows {
    let previous = Defaults[.GeneralDefSettings].redditCredentialSelectedID
    defer { Defaults[.GeneralDefSettings].redditCredentialSelectedID = previous }
    Defaults[.GeneralDefSettings].redditCredentialSelectedID = id
    try operation()
  }

  @Test(arguments: [false, true])
  func typingAnAppIDAndDeletingItKeepsTheSignIn(web: Bool) {
    let account = web ? webAccount() : apiAccount()
    let manager = RedditCredentialsManager(credentials: [account])
    var draft = CredentialDraft(account)
    draft.setApp(id: draft.app.id + "x")
    #expect(!draft.account.isSignedIn)
    #expect(draft.hasChanges)
    draft.setApp(id: String(draft.app.id.dropLast()))
    #expect(!draft.hasChanges)
    withSelection(account.id) {
      manager.saveDraft(draft)
      #expect(manager.credentials == [account])
    }
  }

  @Test func savingAnUnchangedDraftKeepsWhatWasRenewedMeanwhile() throws {
    let account = webAccount()
    let authorization = try #require(account.authorizationID)
    let cookies = try #require(account.webSessionCookies)
    let manager = RedditCredentialsManager(credentials: [account])
    let token = RedditCredential.AccessToken(token: "placeholder-token", expiration: 3600, lastRefresh: Date())
    withSelection(account.id) {
      manager.updateWebAccessToken(token, cookies: "reddit_session=placeholder-renewed-session", renewedFrom: cookies, for: authorization)
      manager.saveDraft(CredentialDraft(account))
      #expect(manager.credentials.first?.webSessionCookies == "reddit_session=placeholder-renewed-session")
      #expect(manager.credentials.first?.accessToken == token)
    }
  }

  @Test func anAuthorizationOnlyCountsForTheAppItWasGivenTo() {
    var draft = CredentialDraft()
    draft.setApp(id: " \(app.id) ", secret: app.secret)
    #expect(draft.app == app)
    let account = RedditCredential(id: draft.id, signIn: .init(app: app, refreshToken: "placeholder-grant"))
    draft.authorize(account)
    #expect(draft.account == account)
    draft.setApp(secret: "placeholder-other-secret")
    #expect(!draft.account.isSignedIn)
    draft.setApp(secret: app.secret)
    #expect(draft.account == account)
  }

  @Test func renewingATokenInTheEditorIsNotAChange() throws {
    let account = apiAccount()
    var draft = CredentialDraft(account)
    let token = RedditCredential.AccessToken(token: "placeholder-token", expiration: 3600, lastRefresh: Date())
    try draft.renew(token, for: #require(account.authorizationID))
    #expect(draft.account.accessToken == token)
    #expect(!draft.hasChanges)
  }

  @Test func deletingTheSelectedAccountFallsBackToASignedInOne() {
    let selected = apiAccount()
    let signedOut = RedditCredential(signIn: .signedOut(.webSession), user: .init(name: "placeholder-signed-out"))
    let valid = apiAccount("placeholder-other-grant")
    let manager = RedditCredentialsManager(credentials: [selected, signedOut, valid])
    withSelection(selected.id) {
      manager.deleteCred(selected)
      #expect(manager.selectedCredential == valid)
      #expect(Defaults[.GeneralDefSettings].redditCredentialSelectedID == valid.id)
      manager.deleteCred(valid)
      #expect(manager.selectedCredential == signedOut)
    }
    #expect(RedditCredentialsManager(credentials: [signedOut, valid]).selectedCredential(id: nil) == valid)
  }
}

struct StoredCredentialFormatTests {
  private static let id = "6F9619FF-8B86-D011-B42D-00C04FC964FF"
  private static let token = #"{"token":"placeholder-token","expiration":3600,"lastRefresh":1000}"#

  private func decode(_ fields: String) throws -> RedditCredential {
    try JSONDecoder().decode(RedditCredential.self, from: Data(#"{"id":"\#(Self.id)",\#(fields)}"#.utf8))
  }

  private func stored(_ credential: RedditCredential) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(credential)) as? [String: Any])
  }

  @Test func accountsSavedByEarlierVersionsKeepTheirSignIn() throws {
    let uuid = try #require(UUID(uuidString: Self.id))
    let app = RedditCredential.APIApp(id: "placeholder-app-id", secret: "placeholder-secret")
    let token = RedditCredential.AccessToken(token: "placeholder-token", expiration: 3600, lastRefresh: Date(timeIntervalSinceReferenceDate: 1000))

    let first = try decode(#""apiAppID":"placeholder-app-id","apiAppSecret":"placeholder-secret","refreshToken":"placeholder-refresh""#)
    #expect(first.signIn == .apiKey(.init(app: app, refreshToken: "placeholder-refresh")))

    let api = try decode(#""apiAppID":"placeholder-app-id","apiAppSecret":"placeholder-secret","accessToken":\#(Self.token),"refreshToken":"placeholder-refresh","userName":"placeholder","profilePicture":"https://example.com/a.png","signInMethod":"apiKey","webSessionID":"00000000-0000-0000-0000-000000000001""#)
    #expect(api.id == uuid)
    #expect(api.signIn == .apiKey(.init(app: app, refreshToken: "placeholder-refresh", accessToken: token)))
    #expect(api.user == RedditUser(name: "placeholder"))
    #expect(api.profilePicture == "https://example.com/a.png")

    let sessionID = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
    let web = try decode(#""apiAppID":"","apiAppSecret":"","accessToken":\#(Self.token),"userName":"placeholder","_userAgent":"placeholder-agent","signInMethod":"webSession","webSessionCookies":"reddit_session=placeholder","webSessionID":"00000000-0000-0000-0000-000000000001""#)
    #expect(web.signIn == .webSession(.init(id: sessionID, cookies: "reddit_session=placeholder", accessToken: token)))
    #expect(web.userAgent == "placeholder-agent")

    let signedOutWeb = try decode(#""apiAppID":"","apiAppSecret":"","userName":"placeholder","signInMethod":"webSession","webSessionID":"00000000-0000-0000-0000-000000000001""#)
    #expect(signedOutWeb.signIn == .signedOut(.webSession))
    #expect(signedOutWeb.userName == "placeholder")

    let unauthorized = try decode(#""apiAppID":"placeholder-app-id","apiAppSecret":"placeholder-secret","signInMethod":"apiKey","webSessionID":"00000000-0000-0000-0000-000000000001""#)
    #expect(unauthorized.signIn == .signedOut(.apiKey(app)))
  }

  @Test(arguments: [
    #""apiAppID":"","apiAppSecret":"","refreshToken":"placeholder-refresh""#,
    #""apiAppID":"placeholder-app-id","apiAppSecret":"","refreshToken":"""#,
    #""apiAppID":"placeholder-app-id","apiAppSecret":"","accessToken":\#(token)"#,
    #""apiAppID":"","apiAppSecret":"","signInMethod":"webSession","webSessionCookies":"""#,
  ])
  func recordsThatCouldNeverSendARequestLoadAsSignedOut(fields: String) throws {
    let credential = try decode(fields)
    #expect(!credential.isSignedIn)
    #expect(credential.authorizationID == nil)
    #expect(credential.validationStatus != .authorized)
  }

  @Test func earlierVersionsCanReadWhatThisOneSaves() throws {
    let token = RedditCredential.AccessToken(token: "placeholder-token", expiration: 3600, lastRefresh: Date(timeIntervalSinceReferenceDate: 1000))
    let api = try stored(RedditCredential(apiAppID: "placeholder-app-id", apiAppSecret: "placeholder-secret", accessToken: token.token, refreshToken: "placeholder-refresh", lastRefresh: token.lastRefresh, userName: "placeholder"))
    #expect(api["apiAppID"] as? String == "placeholder-app-id")
    #expect(api["apiAppSecret"] as? String == "placeholder-secret")
    #expect(api["refreshToken"] as? String == "placeholder-refresh")
    #expect(api["signInMethod"] as? String == "apiKey")
    #expect(api["userName"] as? String == "placeholder")
    #expect((api["accessToken"] as? [String: Any])?["token"] as? String == "placeholder-token")

    let known = RedditCredential(signIn: .signedOut(.webSession), user: .init(id: "placeholder-id", name: "placeholder"))
    #expect(try stored(known)["userID"] as? String == "placeholder-id")
    #expect(try JSONDecoder().decode(RedditCredential.self, from: JSONEncoder().encode(known)) == known)

    let account = RedditCredential.web("reddit_session=placeholder", accessToken: token)
    guard case let .webSession(session) = account.signIn else { throw CancellationError() }
    let web = try stored(account)
    #expect((web["apiAppID"] as? String)?.isEmpty == true)
    #expect((web["apiAppSecret"] as? String)?.isEmpty == true)
    #expect(web["signInMethod"] as? String == "webSession")
    #expect(web["webSessionCookies"] as? String == "reddit_session=placeholder")
    #expect(web["webSessionID"] as? String == session.id.uuidString)

    let signedOut = try stored(RedditCredential(signIn: .signedOut(.webSession), user: .init(name: "placeholder")))
    #expect(signedOut["signInMethod"] as? String == "webSession")
    #expect(signedOut["webSessionCookies"] == nil)
    #expect((signedOut["apiAppID"] as? String)?.isEmpty == true)
  }
}
