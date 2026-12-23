import Foundation
@testable import HelioKit

extension RedditCredential {
  init(apiAppID: String = "", apiAppSecret: String = "", accessToken: String? = nil, refreshToken: String?, expiration: Int = 3600, lastRefresh: Date = Date(), userName: String? = nil) {
    let token = accessToken.map { AccessToken(token: $0, expiration: expiration, lastRefresh: lastRefresh) }
    self.init(signIn: .init(app: .init(id: apiAppID, secret: apiAppSecret), refreshToken: refreshToken, accessToken: token), user: RedditUser(name: userName))
  }

  static func web(_ cookies: String, accessToken: AccessToken? = nil, userName: String? = nil) -> RedditCredential {
    RedditCredential(signIn: .webSession(.init(cookies: cookies, accessToken: accessToken)), user: RedditUser(name: userName))
  }

  private mutating func replaceSignIn(_ signIn: SignIn) {
    let userAgent = _userAgent
    self = RedditCredential(id: id, signIn: signIn, user: user, profilePicture: profilePicture)
    _userAgent = userAgent
  }

  mutating func replaceGrant(_ refreshToken: String, appID: String? = nil) {
    replaceSignIn(.init(app: .init(id: appID ?? apiApp?.id ?? "", secret: apiApp?.secret ?? ""), refreshToken: refreshToken, accessToken: accessToken))
  }

  mutating func replaceToken(_ token: AccessToken) {
    switch signIn {
    case var .apiKey(key):
      key.accessToken = token
      replaceSignIn(.apiKey(key))
    case var .webSession(session):
      session.accessToken = token
      replaceSignIn(.webSession(session))
    case .signedOut: break
    }
  }

  mutating func replaceCookies(_ cookies: String) {
    replaceSignIn(.webSession(.init(cookies: cookies)))
  }

  mutating func signOut() {
    self = RedditCredential(id: id, signIn: .signedOut(apiApp.map { .apiKey($0) } ?? .webSession))
  }
}
