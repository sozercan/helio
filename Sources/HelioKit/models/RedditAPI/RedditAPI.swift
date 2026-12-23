import Alamofire
import AuthenticationServices
import Combine
import Defaults
import Foundation
import KeychainAccess
import os
import SwiftUI

@Observable
class RedditAPI {
  static let shared = RedditAPI()
  static let redditApiURLBase = "https://oauth.reddit.com"
  static let redditWWWApiURLBase = "https://www.reddit.com"
  static let appURLScheme = "helioapp"
  static let routeLogger = Logger(subsystem: "com.sertacozercan.helio", category: "WebSessionRoute")
  static let appRedirectURI: String = "https://sozercan.github.io/helio/auth-success"

  let session: Session
  private let routeHealth: WebSessionRouteHealth

  init(session: Session = AF, routeHealth: WebSessionRouteHealth = .shared) {
    self.session = session
    self.routeHealth = routeHealth
  }

  enum WebSessionAuth {
    case bearer
    case cookie(host: String? = nil)

    var isCookie: Bool {
      if case .cookie = self {
        true
      } else {
        false
      }
    }
  }

  struct SignedOutAnswer: Error {}

  func fetchRequestHeaders(
    force: Bool = false,
    account: RedditCredential?,
    saveToken: Bool = true,
    rejectedToken: String? = nil,
    webSessionAuth: WebSessionAuth = .bearer,
    requestURL: String? = nil,
  ) async -> HTTPHeaders? {
    var headers: HTTPHeaders = [
      "User-Agent": RedditCredential.defaultUserAgent(),
    ]
    if let account {
      if account.isWebSession, case .cookie = webSessionAuth {
        guard let session = await currentWebSession(for: account) else { return nil }
        headers["Cookie"] = session.cookies
        headers["Referer"] = Self.originReferer(for: requestURL)
        headers["User-Agent"] = session.userAgent
      } else if let accessToken = await account.getUpToDateToken(forceRenew: force, saveToken: saveToken, rejectedToken: rejectedToken) {
        headers["Authorization"] = "Bearer \(accessToken.token)"
        headers["User-Agent"] = account.userAgent
      } else {
        return nil
      }
    }

    // swiftlint:disable:next no_shared_web_state
    HTTPCookieStorage.shared.cookies?.forEach(HTTPCookieStorage.shared.deleteCookie)

    return headers
  }

  private func currentWebSession(for credential: RedditCredential) async -> (cookies: String, userAgent: String)? {
    guard let authorization = credential.authorizationID else { return nil }
    let installed = await RedditCredentialsManager.installed(credential.id)
    let current = if let installed, installed.authorizationID == authorization {
      installed
    } else {
      credential
    }
    guard let cookies = current.webSessionCookies else { return nil }
    return (cookies, current.userAgent)
  }

  static func resolveURL(_ url: String, for credential: RedditCredential, webSessionAuth: WebSessionAuth) -> String {
    guard
      credential.isWebSession,
      case let .cookie(host?) = webSessionAuth,
      var components = URLComponents(string: url)
    else { return url }
    components.host = host
    return components.string ?? url
  }

  static func originReferer(for url: String?) -> String {
    guard
      let url,
      let components = URLComponents(string: url),
      let scheme = components.scheme,
      let host = components.host
    else { return "\(redditWWWApiURLBase)/" }
    return "\(scheme)://\(host)/"
  }

  private let reqModifier: Session.RequestModifier = { urlReq in
    urlReq.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
    urlReq.httpShouldHandleCookies = false
  }

  private struct AttemptOutcome<D> {
    let result: Result<D, AFError>
    let isRouteRefusal: Bool
  }

  private func recordOutcome<D>(
    _ response: DataResponse<D, AFError>,
    requestURL: String,
    account: RedditCredential,
    routeAuth: WebSessionAuth,
  ) -> AttemptOutcome<D> {
    let authorization = account.authorizationID
    let result = RedditRateLimit.shared.recording(response, account: account.id, authorization: authorization)
    if account.isWebSession, routeAuth.isCookie, case .success = result, WebSessionRouteHealth.isSignedOutListing(response.data) {
      Self.routeLogger.info("\(WebSessionRoutePlanner.logLabel(forPattern: WebSessionRoutePlanner.patternKey(for: requestURL)), privacy: .public) answered signed out by \(URLComponents(string: requestURL)?.host ?? "?", privacy: .public)")
      return AttemptOutcome(result: .failure(.responseValidationFailed(reason: .customValidationFailed(error: SignedOutAnswer()))), isRouteRefusal: true)
    }
    if case .success = result,
       GatedSubredditStore.isListingOrSearchURL(requestURL),
       let sub = GatedSubredditStore.subredditName(from: requestURL)
    {
      GatedSubredditStore.shared.clear(subreddit: sub, authorization: authorization)
    } else if response.response?.statusCode == 403,
              let sub = GatedSubredditStore.subredditName(from: requestURL),
              let warning = GatedSubredditStore.parse(from: response.data, subreddit: sub)
    {
      GatedSubredditStore.shared.record(warning, authorization: authorization)
    }
    let isRefusal = WebSessionRouteHealth.isRouteRefusal(response: response.response, data: response.data)
    return AttemptOutcome(result: result, isRouteRefusal: isRefusal)
  }

  func doRequest<D: Decodable>(
    _ url: String,
    method: HTTPMethod,
    params: (some Encodable)? = nil,
    paramsLocation: URLEncodedFormParameterEncoder.Destination = .httpBody,
    decodable: D.Type,
    account: RedditCredential,
    attempt: Int = 0,
    saveToken: Bool = true,
    webSessionAuth: WebSessionAuth = .bearer,
  ) async -> Result<D, AFError> {
    await executeWithWebSessionFallback(
      url: url,
      method: method,
      credential: account,
      defaultAuth: webSessionAuth,
    ) { resolvedURL, routeAuth in
      var lastRefusal = false
      let result = await self._doRequest(attempt: attempt, account: account, saveToken: saveToken, webSessionAuth: routeAuth, requestURL: resolvedURL) { headers in
        let req = session.request(resolvedURL, method: method, parameters: params, encoder: URLEncodedFormParameterEncoder(destination: paramsLocation), headers: headers, requestModifier: reqModifier).validate()
        let outcome = await recordOutcome(req.serializingDecodable(decodable).response, requestURL: resolvedURL, account: account, routeAuth: routeAuth)
        lastRefusal = outcome.isRouteRefusal
        return outcome.result
      }
      return AttemptOutcome(result: result, isRouteRefusal: lastRefusal)
    }
  }

  func doRequest<D: Decodable>(
    _ url: String,
    method: HTTPMethod,
    decodable: D.Type,
    account: RedditCredential,
    attempt: Int = 0,
    saveToken: Bool = true,
    webSessionAuth: WebSessionAuth = .bearer,
  ) async -> Result<D, AFError> {
    await executeWithWebSessionFallback(
      url: url,
      method: method,
      credential: account,
      defaultAuth: webSessionAuth,
    ) { resolvedURL, routeAuth in
      var lastRefusal = false
      let result = await self._doRequest(attempt: attempt, account: account, saveToken: saveToken, webSessionAuth: routeAuth, requestURL: resolvedURL) { headers in
        let req = session.request(resolvedURL, method: method, parameters: ["raw_json": 1], headers: headers, requestModifier: reqModifier).validate()
        let outcome = await recordOutcome(req.serializingDecodable(decodable).response, requestURL: resolvedURL, account: account, routeAuth: routeAuth)
        lastRefusal = outcome.isRouteRefusal
        return outcome.result
      }
      return AttemptOutcome(result: result, isRouteRefusal: lastRefusal)
    }
  }

  private func executeWithWebSessionFallback<D>(
    url: String,
    method: HTTPMethod,
    credential: RedditCredential,
    defaultAuth: WebSessionAuth,
    perform: (String, WebSessionAuth) async -> AttemptOutcome<D>,
  ) async -> Result<D, AFError> {
    guard
      credential.isWebSession,
      WebSessionRoutePlanner.isFallbackEligible(method: method, url: url)
    else {
      let resolvedURL = Self.resolveURL(url, for: credential, webSessionAuth: defaultAuth)
      return await perform(resolvedURL, defaultAuth).result
    }

    let pattern = WebSessionRoutePlanner.patternKey(for: url)
    let logLabel = WebSessionRoutePlanner.logLabel(forPattern: pattern)
    let authorization = credential.authorizationID
    let allRoutes = WebSessionRoutePlanner.routes(for: url, method: method, defaultAuth: defaultAuth)
    let candidateRoutes = routeHealth.orderedRoutes(allRoutes, account: credential.id, authorization: authorization, pattern: pattern)
    guard !candidateRoutes.isEmpty else {
      return .failure(.responseValidationFailed(reason: .unacceptableStatusCode(code: 403)))
    }

    var lastResult: Result<D, AFError>?
    var blockedRoutes: [WebSessionRoute] = []
    for route in candidateRoutes {
      let resolvedURL = route.apply(to: url)
      let outcome = await perform(resolvedURL, route.webSessionAuth)
      switch outcome.result {
      case .success:
        Self.routeLogger.debug("\(logLabel, privacy: .public) answered by \(route.host, privacy: .public)")
        if !blockedRoutes.isEmpty {
          Self.routeLogger.info("\(logLabel, privacy: .public) answered by \(route.host, privacy: .public) after \(blockedRoutes.map(\.host).joined(separator: ","), privacy: .public) refused")
        }
        for blocked in blockedRoutes {
          routeHealth.recordBlock(account: credential.id, authorization: authorization, pattern: pattern, route: blocked)
        }
        routeHealth.recordSuccess(account: credential.id, authorization: authorization, pattern: pattern, route: route)
        return outcome.result
      case .failure:
        lastResult = outcome.result
        guard outcome.isRouteRefusal else {
          return outcome.result
        }
        Self.routeLogger.info("\(logLabel, privacy: .public) refused by \(route.host, privacy: .public)")
        if routeHealth.wasPreviouslyCooledDown(account: credential.id, authorization: authorization, pattern: pattern, route: route) {
          routeHealth.recordBlock(account: credential.id, authorization: authorization, pattern: pattern, route: route)
        } else {
          blockedRoutes.append(route)
        }
      }
    }
    return lastResult ?? .failure(.explicitlyCancelled)
  }

  func doRequest(
    _ url: String,
    method: HTTPMethod,
    params: some Encodable,
    paramsLocation: URLEncodedFormParameterEncoder.Destination = .httpBody,
    account: RedditCredential,
    attempt: Int = 0,
    saveToken: Bool = true,
    webSessionAuth: WebSessionAuth = .bearer,
  ) async -> Result<String, AFError> {
    let resolvedURL = Self.resolveURL(url, for: account, webSessionAuth: webSessionAuth)
    return await self._doRequest(attempt: attempt, account: account, saveToken: saveToken, webSessionAuth: webSessionAuth, requestURL: resolvedURL) { headers in
      let req = session.request(resolvedURL, method: method, parameters: params, encoder: URLEncodedFormParameterEncoder(destination: paramsLocation), headers: headers, requestModifier: reqModifier).validate()
      return await RedditRateLimit.shared.recording(req.serializingString().response, account: account.id, authorization: account.authorizationID)
    }
  }

  func doJSONRequest(
    _ url: String,
    method: HTTPMethod,
    body: some Encodable,
    account: RedditCredential,
    attempt: Int = 0,
    saveToken: Bool = true,
    webSessionAuth: WebSessionAuth = .bearer,
  ) async -> Result<String, AFError> {
    let resolvedURL = Self.resolveURL(url, for: account, webSessionAuth: webSessionAuth)
    return await self._doRequest(attempt: attempt, account: account, saveToken: saveToken, webSessionAuth: webSessionAuth, requestURL: resolvedURL) { headers in
      let req = session.request(resolvedURL, method: method, parameters: body, encoder: JSONParameterEncoder.default, headers: headers, requestModifier: reqModifier).validate()
      return await RedditRateLimit.shared.recording(req.serializingString().response, account: account.id, authorization: account.authorizationID)
    }
  }

  func _doRequest<D: Decodable>(
    attempt: Int = 0,
    forceAuth: Bool = false,
    account: RedditCredential?,
    saveToken: Bool = true,
    rejectedToken: String? = nil,
    renewedToken: Bool = false,
    webSessionAuth: WebSessionAuth = .bearer,
    requestURL: String? = nil,
    req: (HTTPHeaders) async -> Result<D, AFError>,
  ) async -> Result<D, AFError> {
    guard !Task.isCancelled else { return .failure(.explicitlyCancelled) }
    if let account, RedditRateLimit.shared.limitedUntil(account: account.id, authorization: account.authorizationID, host: RedditRateLimit.host(of: requestURL)) != nil {
      return .failure(RedditRateLimit.limitedError)
    }
    guard let headers = await fetchRequestHeaders(force: forceAuth, account: account, saveToken: saveToken, rejectedToken: rejectedToken, webSessionAuth: webSessionAuth, requestURL: requestURL) else {
      return .failure(.serverTrustEvaluationFailed(reason: .noPublicKeysFound))
    }
    guard !Task.isCancelled else { return .failure(.explicitlyCancelled) }

    let result = await req(headers)
    guard case let .failure(error) = result, !Task.isCancelled else { return result }
    if account != nil, !renewedToken, error.responseCode == 401, let auth = headers["Authorization"] {
      let rejected = String(auth.dropFirst("Bearer ".count))
      return await self._doRequest(attempt: attempt, forceAuth: true, account: account, saveToken: saveToken,
                                   rejectedToken: rejected, renewedToken: true, webSessionAuth: webSessionAuth, requestURL: requestURL, req: req)
    }
    if attempt < Self.maxRetries, Self.isTransient(error) {
      try? await Task.sleep(for: .milliseconds(300 * (attempt + 1)))
      return await self._doRequest(attempt: attempt + 1, account: account, saveToken: saveToken,
                                   rejectedToken: rejectedToken, renewedToken: renewedToken, webSessionAuth: webSessionAuth, requestURL: requestURL, req: req)
    }
    return result
  }

  static let maxRetries = 2
  static let withoutTransientRetries = maxRetries

  static func isTransient(_ error: AFError) -> Bool {
    if let code = error.responseCode {
      return (500 ... 599).contains(code)
    }
    guard case let .sessionTaskFailed(underlying) = error, let urlError = underlying as? URLError else { return false }
    switch urlError.code {
    case .timedOut, .networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed:
      return true
    default:
      return false
    }
  }

  func signIn(app: RedditCredential.APIApp, id: UUID, authCode: String) async -> RedditCredential? {
    guard !app.id.isEmpty else { return nil }
    let headers = await fetchRequestHeaders(account: nil)
    let code = authCode.hasSuffix("#_") ? String(authCode.dropLast(2)) : authCode
    let response = await AF.request(
      "\(RedditAPI.redditWWWApiURLBase)/api/v1/access_token",
      method: .post,
      parameters: GetAccessTokenPayload(code: code),
      encoder: URLEncodedFormParameterEncoder(destination: .httpBody),
      headers: headers,
    )
    .authenticate(username: app.id, password: app.secret, persistence: .none)
    .serializingDecodable(GetAccessTokenResponse.self).response
    switch response.result {
    case let .success(data):
      let token = RedditCredential.AccessToken(token: data.access_token, expiration: data.expires_in, lastRefresh: Date())
      var account = RedditCredential(id: id, signIn: .init(app: app, refreshToken: data.refresh_token, accessToken: token))
      guard let me = await fetchMe(account: account, saveToken: false) else { return nil }
      account.setProfile(from: me)
      return account
    case .failure:
      return nil
    }
  }

  enum AuthorizationResult { case code(String), cancelled, failed }

  @MainActor
  func authorize(appID: String, using session: WebAuthenticationSession) async -> AuthorizationResult {
    let state = UUID().uuidString
    do {
      let callbackURL = try await session.authenticate(
        using: getAuthorizationCodeURL(appID, state: state),
        callbackURLScheme: Self.appURLScheme,
        preferredBrowserSession: .shared,
      )
      guard let code = Self.authCode(from: callbackURL, state: state) else { return .failed }
      return .code(code)
    } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
      return .cancelled
    } catch {
      return .failed
    }
  }

  static func authCode(from url: URL, state: String) -> String? {
    guard
      url.scheme == appURLScheme,
      url.host == "auth-success",
      let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
      query.first(where: { $0.name == "state" })?.value == state,
      let code = query.first(where: { $0.name == "code" })?.value
    else { return nil }
    return code
  }

  func getAuthorizationCodeURL(_ appID: String, state: String) -> URL {
    let response_type = "code"
    let redirect_uri: String = RedditAPI.appRedirectURI
    let duration = "permanent"
    let scope = "account,identity,edit,flair,history,modconfig,modflair,modlog,modposts,modwiki,mysubreddits,privatemessages,read,report,save,submit,subscribe,vote,wikiedit,wikiread"

    return URL(string: "https://www.reddit.com/api/v1/authorize.compact?client_id=\(appID.trimmingCharacters(in: .whitespaces))&response_type=\(response_type)&state=\(state)&redirect_uri=\(redirect_uri)&duration=\(duration)&scope=\(scope)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)!)!
  }

  struct RefreshAccessTokenResponse: Decodable {
    let access_token: String
    let token_type: String
    let expires_in: Int
    let scope: String
  }

  struct GetAccessTokenResponse: Decodable {
    let access_token: String
    let token_type: String
    let refresh_token: String
    let scope: String
    let expires_in: Int
  }

  struct RefreshAccessTokenPayload: Encodable {
    let grant_type = "refresh_token"
    let refresh_token: String
  }

  struct GetAccessTokenPayload: Encodable {
    let grant_type = "authorization_code"
    let code: String
    let redirect_uri = RedditAPI.appRedirectURI
  }
}

struct ListingChild<T: Codable & Hashable>: Codable, Defaults.Serializable, Hashable {
  let kind: String?
  var data: T?
}

struct Listing<T: Codable & Hashable>: Codable, Defaults.Serializable, Hashable {
  let kind: String?
  var data: ListingData<T>?
}

struct ListingData<T: Codable & Hashable>: Codable, Defaults.Serializable, Hashable {
  let after: String?
  let dist: Int?
  let modhash: String?
  let geo_filter: String?
  var children: [ListingChild<T>]?
  var skippedChildren = 0

  private enum CodingKeys: String, CodingKey {
    case after, dist, modhash, geo_filter, children
  }
}

extension ListingData {
  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    after = try container.decodeIfPresent(String.self, forKey: .after)
    dist = try container.decodeIfPresent(Int.self, forKey: .dist)
    modhash = try container.decodeIfPresent(String.self, forKey: .modhash)
    geo_filter = try container.decodeIfPresent(String.self, forKey: .geo_filter)
    guard let lossyChildren = try container.decodeIfPresent([LossyListingChild<T>].self, forKey: .children) else {
      children = nil
      return
    }
    let decoded = lossyChildren.compactMap(\.value)
    let errors = lossyChildren.compactMap(\.error)
    if decoded.isEmpty, let error = errors.first {
      throw error
    }
    for error in errors {
      listingLogger.error("Skipping a listing item that failed to decode: \(String(describing: error), privacy: .private)")
    }
    children = decoded
    skippedChildren = errors.count
  }
}

private let listingLogger = Logger(subsystem: "com.sertacozercan.helio", category: "Listing")

private struct LossyListingChild<T: Codable & Hashable>: Decodable {
  let value: ListingChild<T>?
  let error: Error?

  init(from decoder: Decoder) throws {
    do {
      value = try ListingChild<T>(from: decoder)
      error = nil
    } catch {
      value = nil
      self.error = error
    }
  }
}

enum Either<A: Codable & Hashable, B: Codable & Hashable>: Codable, Hashable {
  case first(A)
  case second(B)

  init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()

    do {
      let firstType = try container.decode(A.self)
      self = .first(firstType)
    } catch let firstError {
      do {
        let secondType = try container.decode(B.self)
        self = .second(secondType)
      } catch let secondError {
        let context = DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Type mismatch for both types.", underlyingError: Swift.DecodingError.typeMismatch(Any.self, DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "First type error: \(firstError). Second type error: \(secondError)")))
        throw DecodingError.dataCorrupted(context)
      }
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case let .first(value):
      try container.encode(value)
    case let .second(value):
      try container.encode(value)
    }
  }
}
