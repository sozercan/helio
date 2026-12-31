import Alamofire
import AuthenticationServices
import Foundation
import os
import SwiftUI

@Observable
class RedditAPI {
  static let shared = RedditAPI()
  static let redditApiURLBase = "https://oauth.reddit.com"
  static let redditWWWApiURLBase = "https://www.reddit.com"
  static let appURLScheme = "helioapp"
  static let authRedirectHost = "auth-success"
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

  private func reqModifier(timeout: TimeInterval? = nil) -> Session.RequestModifier {
    { urlReq in
      urlReq.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
      urlReq.httpShouldHandleCookies = false
      if let timeout {
        urlReq.timeoutInterval = timeout
      }
    }
  }

  private struct AttemptOutcome<D> {
    let result: Result<D, RequestFailure>
    let isRouteRefusal: Bool
  }

  private func answer<D>(_ response: DataResponse<D, AFError>, requestURL: String, account: RedditCredential) -> Result<D, RequestFailure> {
    let authorization = account.authorizationID
    RedditRateLimit.shared.record(response.response, account: account.id, authorization: authorization)
    return response.result.mapError { error in
      switch error.responseCode {
      case 429: .rateLimited(until: RedditRateLimit.shared.limitedUntil(account: account.id, authorization: authorization, host: RedditRateLimit.host(of: requestURL)))
      case 403: GatedSubredditWarning(answer: response.data, requestURL: requestURL).map { .gated($0) } ?? .status(403)
      default: RequestFailure(error)
      }
    }
  }

  private func routeOutcome<D>(
    _ response: DataResponse<D, AFError>,
    requestURL: String,
    account: RedditCredential,
    routeAuth: WebSessionAuth,
  ) -> AttemptOutcome<D> {
    let result = answer(response, requestURL: requestURL, account: account)
    if account.isWebSession, routeAuth.isCookie, case .success = result, WebSessionRouteHealth.isSignedOutListing(response.data) {
      Self.routeLogger.info("\(WebSessionRoutePlanner.logLabel(forPattern: WebSessionRoutePlanner.patternKey(for: requestURL)), privacy: .public) answered signed out by \(URLComponents(string: requestURL)?.host ?? "?", privacy: .public)")
      return AttemptOutcome(result: .failure(.refused), isRouteRefusal: true)
    }
    guard WebSessionRouteHealth.isRouteRefusal(response: response.response, data: response.data) else {
      return AttemptOutcome(result: result, isRouteRefusal: false)
    }
    return AttemptOutcome(result: result.mapError { _ in .refused }, isRouteRefusal: true)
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
  ) async -> Result<D, RequestFailure> {
    await executeWithWebSessionFallback(
      url: url,
      method: method,
      credential: account,
      defaultAuth: webSessionAuth,
    ) { resolvedURL, routeAuth in
      var lastRefusal = false
      let result = await self._doRequest(attempt: attempt, account: account, saveToken: saveToken, webSessionAuth: routeAuth, requestURL: resolvedURL, retriesOnceAfterTimeout: Self.retriesOnceAfterTimeout(method, saveToken: saveToken)) { headers, timeout in
        let req = session.request(resolvedURL, method: method, parameters: params, encoder: URLEncodedFormParameterEncoder(destination: paramsLocation), headers: headers, requestModifier: reqModifier(timeout: timeout)).validate()
        let outcome = await routeOutcome(req.serializingDecodable(decodable).response, requestURL: resolvedURL, account: account, routeAuth: routeAuth)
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
  ) async -> Result<D, RequestFailure> {
    await executeWithWebSessionFallback(
      url: url,
      method: method,
      credential: account,
      defaultAuth: webSessionAuth,
    ) { resolvedURL, routeAuth in
      var lastRefusal = false
      let result = await self._doRequest(attempt: attempt, account: account, saveToken: saveToken, webSessionAuth: routeAuth, requestURL: resolvedURL, retriesOnceAfterTimeout: Self.retriesOnceAfterTimeout(method, saveToken: saveToken)) { headers, timeout in
        let req = session.request(resolvedURL, method: method, parameters: ["raw_json": 1], headers: headers, requestModifier: reqModifier(timeout: timeout)).validate()
        let outcome = await routeOutcome(req.serializingDecodable(decodable).response, requestURL: resolvedURL, account: account, routeAuth: routeAuth)
        lastRefusal = outcome.isRouteRefusal
        return outcome.result
      }
      return AttemptOutcome(result: result, isRouteRefusal: lastRefusal)
    }
  }

  func fetchPage<Item: Codable & Hashable>(
    _ url: String,
    params: some Encodable,
    account: RedditCredential,
    webSessionAuth: WebSessionAuth = .bearer,
  ) async -> PageResult<Item> {
    await doRequest(url, method: .get, params: params, paramsLocation: .queryString, decodable: Listing<Item>.self, account: account, webSessionAuth: webSessionAuth)
      .flatMap { Page($0).map { .success($0) } ?? .failure(.unreadable) }
  }

  private func executeWithWebSessionFallback<D>(
    url: String,
    method: HTTPMethod,
    credential: RedditCredential,
    defaultAuth: WebSessionAuth,
    perform: (String, WebSessionAuth) async -> AttemptOutcome<D>,
  ) async -> Result<D, RequestFailure> {
    guard
      credential.isWebSession,
      WebSessionRoutePlanner.isFallbackEligible(method: method)
    else {
      let resolvedURL = Self.resolveURL(url, for: credential, webSessionAuth: defaultAuth)
      return await perform(resolvedURL, defaultAuth).result
    }

    let pattern = WebSessionRoutePlanner.patternKey(for: url)
    let logLabel = WebSessionRoutePlanner.logLabel(forPattern: pattern)
    let authorization = credential.authorizationID
    let allRoutes = WebSessionRoutePlanner.routes(for: url, defaultAuth: defaultAuth)
    let candidateRoutes = routeHealth.orderedRoutes(allRoutes, account: credential.id, authorization: authorization, pattern: pattern)
    guard !candidateRoutes.isEmpty else {
      return .failure(.refused)
    }

    var lastResult: Result<D, RequestFailure>?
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
    return lastResult ?? .failure(.cancelled)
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
  ) async -> Result<String, RequestFailure> {
    let resolvedURL = Self.resolveURL(url, for: account, webSessionAuth: webSessionAuth)
    return await self._doRequest(attempt: attempt, account: account, saveToken: saveToken, webSessionAuth: webSessionAuth, requestURL: resolvedURL, retriesOnceAfterTimeout: Self.retriesOnceAfterTimeout(method, saveToken: saveToken)) { headers, timeout in
      let req = session.request(resolvedURL, method: method, parameters: params, encoder: URLEncodedFormParameterEncoder(destination: paramsLocation), headers: headers, requestModifier: reqModifier(timeout: timeout)).validate()
      return await answer(req.serializingString(emptyResponseCodes: Set(200 ..< 300)).response, requestURL: resolvedURL, account: account)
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
  ) async -> Result<String, RequestFailure> {
    let resolvedURL = Self.resolveURL(url, for: account, webSessionAuth: webSessionAuth)
    return await self._doRequest(attempt: attempt, account: account, saveToken: saveToken, webSessionAuth: webSessionAuth, requestURL: resolvedURL, retriesOnceAfterTimeout: false) { headers, _ in
      let req = session.request(resolvedURL, method: method, parameters: body, encoder: JSONParameterEncoder.default, headers: headers, requestModifier: reqModifier()).validate()
      return await answer(req.serializingString(emptyResponseCodes: Set(200 ..< 300)).response, requestURL: resolvedURL, account: account)
    }
  }

  func _doRequest<D: Decodable>(account: RedditCredential?, req: (HTTPHeaders) async -> Result<D, RequestFailure>) async -> Result<D, RequestFailure> {
    await _doRequest(account: account, retriesOnceAfterTimeout: false) { headers, _ in await req(headers) }
  }

  private func _doRequest<D: Decodable>(
    attempt: Int = 0,
    forceAuth: Bool = false,
    account: RedditCredential?,
    saveToken: Bool = true,
    rejectedToken: String? = nil,
    renewedToken: Bool = false,
    webSessionAuth: WebSessionAuth = .bearer,
    requestURL: String? = nil,
    retriesOnceAfterTimeout: Bool,
    timeout: TimeInterval? = nil,
    req: (HTTPHeaders, _ timeout: TimeInterval?) async -> Result<D, RequestFailure>,
  ) async -> Result<D, RequestFailure> {
    guard !Task.isCancelled else { return .failure(.cancelled) }
    if let account, let until = RedditRateLimit.shared.limitedUntil(account: account.id, authorization: account.authorizationID, host: RedditRateLimit.host(of: requestURL)) {
      return .failure(.rateLimited(until: until))
    }
    guard let headers = await fetchRequestHeaders(force: forceAuth, account: account, saveToken: saveToken, rejectedToken: rejectedToken, webSessionAuth: webSessionAuth, requestURL: requestURL) else {
      return .failure(.notSignedIn)
    }
    guard !Task.isCancelled else { return .failure(.cancelled) }

    let result = await req(headers, timeout)
    guard case let .failure(error) = result, !Task.isCancelled else { return result }
    if account != nil, !renewedToken, error == .status(401), let auth = headers["Authorization"] {
      let rejected = String(auth.dropFirst("Bearer ".count))
      return await self._doRequest(attempt: attempt, forceAuth: true, account: account, saveToken: saveToken,
                                   rejectedToken: rejected, renewedToken: true, webSessionAuth: webSessionAuth, requestURL: requestURL,
                                   retriesOnceAfterTimeout: retriesOnceAfterTimeout, req: req)
    }
    if attempt < Self.maxRetries, error.isTransient {
      try? await Task.sleep(for: .milliseconds(300 * (attempt + 1)))
      let isLastTry = retriesOnceAfterTimeout && error == .network(.timedOut)
      return await self._doRequest(attempt: isLastTry ? Self.maxRetries : attempt + 1, account: account, saveToken: saveToken,
                                   rejectedToken: rejectedToken, renewedToken: renewedToken, webSessionAuth: webSessionAuth, requestURL: requestURL,
                                   retriesOnceAfterTimeout: retriesOnceAfterTimeout, timeout: isLastTry ? Self.lastTryTimeout : nil, req: req)
    }
    return result
  }

  private static func retriesOnceAfterTimeout(_ method: HTTPMethod, saveToken: Bool) -> Bool {
    let isSigningIn = !saveToken
    return method == .get && !isSigningIn
  }

  static let maxRetries = 2
  static let lastTryTimeout: TimeInterval = 15
  static let withoutTransientRetries = maxRetries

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
      url.host == authRedirectHost,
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
    let expires_in: Int
  }

  struct GetAccessTokenResponse: Decodable {
    let access_token: String
    let refresh_token: String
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

struct ListingChild<T: Codable & Hashable>: Codable, Hashable {
  var data: T?
}

struct Listing<T: Codable & Hashable>: Codable, Hashable {
  var data: ListingData<T>?
}

struct ListingData<T: Codable & Hashable>: Codable, Hashable {
  let after: String?
  var children: [ListingChild<T>]?
  var skippedChildren = 0

  private enum CodingKeys: String, CodingKey {
    case after, children
  }
}

extension ListingData {
  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    after = try container.decodeIfPresent(String.self, forKey: .after)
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
