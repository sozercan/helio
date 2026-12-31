import Alamofire
import CryptoKit
import Defaults
import Foundation
import KeychainAccess
import os
import SwiftUI

struct RedditCredential: Identifiable, Hashable, Sendable {
  static func defaultUserAgent(userName: String? = nil) -> String {
    "ios:com.sertacozercan.helio:v1.6.0 (by /u/\(userName ?? "UnknownUser"))"
  }

  struct APIApp: Hashable, Sendable {
    var id = ""
    var secret = ""
  }

  struct APIKey: Hashable, Sendable {
    let app: APIApp
    let refreshToken: String
    var accessToken: AccessToken?
  }

  struct WebSession: Hashable, Sendable {
    var id = UUID()
    var cookies: String
    var accessToken: AccessToken?
  }

  enum SignIn: Hashable, Sendable {
    case apiKey(APIKey)
    case webSession(WebSession)
    case signedOut(SignedOut)

    init(app: APIApp, refreshToken: String?, accessToken: AccessToken? = nil) {
      if let refreshToken, !refreshToken.isEmpty, !app.id.isEmpty {
        self = .apiKey(APIKey(app: app, refreshToken: refreshToken, accessToken: accessToken))
      } else {
        self = .signedOut(.apiKey(app))
      }
    }
  }

  enum SignedOut: Hashable, Sendable {
    case apiKey(APIApp)
    case webSession
  }

  struct AuthorizationID: Hashable, Sendable {
    let credentialID: UUID
    let grantID: Data

    fileprivate init(credentialID: UUID, _ grant: String...) {
      self.credentialID = credentialID
      var bytes = Data()
      for value in grant {
        bytes.append(contentsOf: "\(value.utf8.count):".utf8)
        bytes.append(contentsOf: value.utf8)
      }
      grantID = Data(SHA256.hash(data: bytes))
    }
  }

  let id: UUID
  private(set) var signIn: SignIn

  var authorizationID: AuthorizationID? {
    switch signIn {
    case let .apiKey(key): AuthorizationID(credentialID: id, "apiKey", key.app.id, key.app.secret, key.refreshToken)
    case let .webSession(session): AuthorizationID(credentialID: id, "webSession", "", "", session.id.uuidString)
    case .signedOut: nil
    }
  }

  var isSignedIn: Bool {
    if case .signedOut = signIn {
      return false
    }
    return true
  }

  var isWebSession: Bool {
    switch signIn {
    case .webSession, .signedOut(.webSession): true
    case .apiKey, .signedOut(.apiKey): false
    }
  }

  var apiApp: APIApp? {
    switch signIn {
    case let .apiKey(key): key.app
    case let .signedOut(.apiKey(app)): app
    case .webSession, .signedOut(.webSession): nil
    }
  }

  var refreshToken: String? {
    if case let .apiKey(key) = signIn {
      return key.refreshToken
    }
    return nil
  }

  var webSessionCookies: String? {
    if case let .webSession(session) = signIn {
      return session.cookies
    }
    return nil
  }

  var accessToken: AccessToken? {
    switch signIn {
    case let .apiKey(key): key.accessToken
    case let .webSession(session): session.accessToken
    case .signedOut: nil
    }
  }

  @discardableResult
  mutating func updateAccessToken(_ token: AccessToken?, for authorization: AuthorizationID) -> Bool {
    guard case var .apiKey(key) = signIn, authorizationID == authorization else { return false }
    if let token {
      if let current = key.accessToken, current.lastRefresh > token.lastRefresh {
        return false
      }
      key.accessToken = token
      signIn = .apiKey(key)
    } else {
      signIn = .signedOut(.apiKey(key.app))
    }
    return true
  }

  @discardableResult
  mutating func updateWebAccessToken(_ token: AccessToken?, cookies: String?, renewedFrom: String, for authorization: AuthorizationID) -> Bool {
    guard case var .webSession(session) = signIn, authorizationID == authorization, session.cookies == renewedFrom else { return false }
    guard let token, let cookies, !cookies.isEmpty else {
      signIn = .signedOut(.webSession)
      return true
    }
    if let current = session.accessToken, current.lastRefresh > token.lastRefresh {
      return false
    }
    session.accessToken = token
    session.cookies = cookies
    signIn = .webSession(session)
    return true
  }

  var user: RedditUser?
  var userName: String? {
    user?.name
  }

  var _userAgent: String?
  var userAgent: String {
    get {
      _userAgent ?? RedditCredential.defaultUserAgent(userName: userName)
    }
    set {
      _userAgent = newValue
    }
  }

  var profilePicture: String?
  @MainActor
  func isInKeychain() -> Bool {
    RedditCredentialsManager.shared.credentials.contains { $0.id == self.id }
  }

  var validationStatus: CredentialValidationState {
    guard case let .signedOut(signedOut) = signIn else { return .authorized }
    switch signedOut {
    case .webSession: return .valid
    case let .apiKey(app) where app.id.count == 22: return .valid
    case let .apiKey(app) where app.id.count > 10: return .maybeValid
    case let .apiKey(app): return app.id.isEmpty ? .empty : .invalid
    }
  }

  init(id: UUID = UUID(), signIn: SignIn = .signedOut(.apiKey(APIApp())), user: RedditUser? = nil, profilePicture: String? = nil) {
    self.id = id
    self.signIn = signIn
    self.user = user
    self.profilePicture = profilePicture
  }

  func isSameUser(as other: RedditCredential) -> Bool {
    guard let user, let otherUser = other.user else { return false }
    return user.isSame(as: otherUser)
  }

  func withID(_ id: UUID) -> RedditCredential {
    var copy = RedditCredential(id: id, signIn: signIn, user: user, profilePicture: profilePicture)
    copy._userAgent = _userAgent
    return copy
  }

  mutating func setProfile(from me: UserData) {
    user = RedditUser(id: me.id, name: me.name)
    if let avatar = firstNonEmptyString(me.subreddit?.icon_img, me.icon_img, me.snoovatar_img), let rootAvatar = rootURL(avatar)?.absoluteString {
      profilePicture = rootAvatar
    }
  }

  private func reusableAccessToken(forceRenew: Bool, rejectedToken: String?) -> AccessToken? {
    guard
      let accessToken,
      accessToken.isFresh,
      accessToken.token != rejectedToken,
      !forceRenew || rejectedToken != nil,
      !isWebSession || RedditWebSession.isCurrentClientToken(accessToken.token)
    else { return nil }
    return accessToken
  }

  var hasUsableToken: Bool {
    reusableAccessToken(forceRenew: false, rejectedToken: nil) != nil
  }

  func getUpToDateToken(forceRenew: Bool = false, saveToken: Bool = true, rejectedToken: String? = nil) async -> AccessToken? {
    guard let authorization = authorizationID else { return nil }
    let installed = await RedditCredentialsManager.installed(id)
    let current = if let installed, installed.authorizationID == authorization {
      installed
    } else {
      self
    }
    if let accessToken = current.reusableAccessToken(forceRenew: forceRenew, rejectedToken: rejectedToken) {
      return accessToken
    }
    let outcome = await AccessTokenRefresher.shared.refresh(for: authorization, forceRenew: forceRenew, rejected: rejectedToken) {
      await current.renewSignIn()
    }
    if saveToken {
      await current.save(outcome, for: authorization)
    }
    return outcome.accessToken
  }

  private func renewSignIn() async -> AccessTokenRefresher.Outcome {
    switch signIn {
    case .signedOut: .failed
    case let .apiKey(key): await key.fetchNewToken()
    case let .webSession(session):
      switch await RedditWebSession.mintToken(cookies: session.cookies, userAgent: userAgent) {
      case let .token(token, cookies): .webSessionToken(token, cookies: cookies)
      case .signedOut: .rejected
      case .failed: .failed
      }
    }
  }

  @MainActor
  private func save(_ outcome: AccessTokenRefresher.Outcome, for authorization: AuthorizationID) {
    let manager = RedditCredentialsManager.shared
    switch outcome {
    case let .token(token): manager.updateAccessToken(token, for: authorization)
    case let .webSessionToken(token, cookies):
      if let webSessionCookies {
        manager.updateWebAccessToken(token, cookies: cookies, renewedFrom: webSessionCookies, for: authorization)
      }
    case .rejected:
      guard let saved = RedditCredentialsManager.getById(id), saved.authorizationID == authorization, saved.accessToken == accessToken else { return }
      if let webSessionCookies {
        manager.updateWebAccessToken(nil, cookies: nil, renewedFrom: webSessionCookies, for: authorization)
      } else {
        manager.updateAccessToken(nil, for: authorization)
      }
    case .failed: break
    }
  }

  struct AccessToken: Equatable, Hashable, Codable, Sendable {
    let token: String
    let expiration: Int
    let lastRefresh: Date

    var isFresh: Bool {
      Date().timeIntervalSince(lastRefresh) < Double(max(0, expiration - 100))
    }
  }

  enum CredentialValidationState: String {
    case authorized, valid, invalid, maybeValid, empty

    func getMeta() -> Meta {
      switch self {
      case .authorized: .init(color: .green, lottieIcon: "thumbup", label: "Perfect", description: "This means you can use this account normally.")
      case .maybeValid, .valid: .init(color: .orange, lottieIcon: "warning-appear", label: "Unauthorized", description: "This means you need to allow your credentials to access your account.")
      case .empty, .invalid: .init(color: .red, lottieIcon: "thumbdown", label: "Invalid", description: "This means that your credential info is wrong.")
      }
    }

    struct Meta: Equatable {
      let color: Color
      let lottieIcon: String
      let label: String
      let description: String
    }
  }
}

private extension RedditCredential.APIKey {
  func fetchNewToken() async -> AccessTokenRefresher.Outcome {
    let payload = RedditAPI.RefreshAccessTokenPayload(refresh_token: refreshToken)
    let result = await RedditAPI.shared._doRequest(account: nil) { headers in
      await AF.request(
        "\(RedditAPI.redditWWWApiURLBase)/api/v1/access_token",
        method: .post,
        parameters: payload,
        encoder: URLEncodedFormParameterEncoder(destination: .httpBody),
        headers: headers,
      )
      .authenticate(username: app.id, password: app.secret, persistence: .none)
      .validate()
      .serializingDecodable(RedditAPI.RefreshAccessTokenResponse.self).response.result.mapError(RequestFailure.init)
    }

    switch result {
    case let .success(data):
      return .token(RedditCredential.AccessToken(token: data.access_token, expiration: data.expires_in, lastRefresh: Date()))
    case let .failure(error):
      Logger(subsystem: "com.sertacozercan.helio", category: "Authentication")
        .error("Access-token refresh failed: \(error.logKind, privacy: .public)")
      return error == .status(401) ? .rejected : .failed
    }
  }
}

extension RedditCredential: Codable {
  private enum StoredSignIn: String, Codable { case apiKey, webSession }

  private enum CodingKeys: String, CodingKey { case id, apiAppID, apiAppSecret, accessToken, refreshToken, userName, profilePicture, _userAgent, signInMethod, webSessionCookies, webSessionID, userID }

  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    id = try values.decode(UUID.self, forKey: .id)
    let app = try APIApp(id: values.decode(String.self, forKey: .apiAppID), secret: values.decode(String.self, forKey: .apiAppSecret))
    let accessToken = try values.decodeIfPresent(AccessToken.self, forKey: .accessToken)
    switch try values.decodeIfPresent(StoredSignIn.self, forKey: .signInMethod) ?? .apiKey {
    case .apiKey:
      signIn = try SignIn(app: app, refreshToken: values.decodeIfPresent(String.self, forKey: .refreshToken), accessToken: accessToken)
    case .webSession:
      if let cookies = try values.decodeIfPresent(String.self, forKey: .webSessionCookies), !cookies.isEmpty {
        signIn = try .webSession(WebSession(id: values.decodeIfPresent(UUID.self, forKey: .webSessionID) ?? id, cookies: cookies, accessToken: accessToken))
      } else {
        signIn = .signedOut(.webSession)
      }
    }
    user = try RedditUser(id: values.decodeIfPresent(String.self, forKey: .userID), name: values.decodeIfPresent(String.self, forKey: .userName))
    profilePicture = try values.decodeIfPresent(String.self, forKey: .profilePicture)
    _userAgent = try values.decodeIfPresent(String.self, forKey: ._userAgent)
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id, forKey: .id)
    try container.encode(apiApp?.id ?? "", forKey: .apiAppID)
    try container.encode(apiApp?.secret ?? "", forKey: .apiAppSecret)
    try container.encodeIfPresent(accessToken, forKey: .accessToken)
    try container.encodeIfPresent(refreshToken, forKey: .refreshToken)
    try container.encodeIfPresent(user?.name, forKey: .userName)
    try container.encodeIfPresent(user?.id, forKey: .userID)
    try container.encodeIfPresent(profilePicture, forKey: .profilePicture)
    try container.encodeIfPresent(_userAgent, forKey: ._userAgent)
    try container.encode(isWebSession ? StoredSignIn.webSession : .apiKey, forKey: .signInMethod)
    try container.encodeIfPresent(webSessionCookies, forKey: .webSessionCookies)
    if case let .webSession(session) = signIn {
      try container.encode(session.id, forKey: .webSessionID)
    }
  }
}
