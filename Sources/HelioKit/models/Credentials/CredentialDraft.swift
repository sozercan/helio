import Foundation

struct CredentialDraft: Hashable, Identifiable, Sendable {
  private(set) var original: RedditCredential
  private var authorized: RedditCredential?
  private(set) var app: RedditCredential.APIApp

  var id: UUID {
    original.id
  }

  init(_ original: RedditCredential = RedditCredential(), app: RedditCredential.APIApp? = nil) {
    self.original = original
    self.app = app ?? original.apiApp ?? RedditCredential.APIApp()
  }

  mutating func setApp(id: String? = nil, secret: String? = nil) {
    if let id {
      app.id = id.replacingOccurrences(of: " ", with: "")
    }
    if let secret {
      app.secret = secret.replacingOccurrences(of: " ", with: "")
    }
  }

  var account: RedditCredential {
    if let authorized, authorized.apiApp == app {
      return authorized
    }
    if app == original.apiApp ?? RedditCredential.APIApp() {
      return original
    }
    return RedditCredential(id: id, signIn: .signedOut(.apiKey(app)), user: original.user, profilePicture: original.profilePicture)
  }

  var hasChanges: Bool {
    account != original
  }

  mutating func authorize(_ account: RedditCredential) {
    authorized = account
  }

  mutating func renew(_ token: RedditCredential.AccessToken, for authorization: RedditCredential.AuthorizationID) {
    original.updateAccessToken(token, for: authorization)
    authorized?.updateAccessToken(token, for: authorization)
  }
}
