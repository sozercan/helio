import Alamofire
import Foundation
import Synchronization
import Testing
@testable import HelioKit

private class RouteRefusalProtocol: URLProtocol, @unchecked Sendable {
  struct Response: Sendable {
    var url: URL?
    var statusCode: Int
    var contentType: String
    var body: Data
    var location: String?
  }

  static let requests = Mutex<[URLRequest]>([])
  static let handler = Mutex<(@Sendable (URLRequest) -> Response)?>(nil)

  override class func canInit(with _: URLRequest) -> Bool {
    true
  }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest {
    request
  }

  override func startLoading() {
    Self.requests.withLock { $0.append(request) }
    let reply = Self.handler.withLock { $0 }?(request) ?? Response(statusCode: 200, contentType: "application/json", body: Data())
    let response = HTTPURLResponse(
      url: reply.url ?? request.url!,
      statusCode: reply.statusCode,
      httpVersion: nil,
      headerFields: ["Content-Type": reply.contentType].merging(reply.location.map { ["Location": $0] } ?? [:]) { $1 },
    )!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: reply.body)
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}
}

@Suite(.serialized)
struct RouteRefusalAndGatedTests {
  private final class Clock: @unchecked Sendable {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    func advance(_ seconds: TimeInterval) {
      now = now.addingTimeInterval(seconds)
    }
  }

  private func webAccount() -> RedditCredential {
    var account = RedditCredential.web("reddit_session=placeholder-cookie")
    account.userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15"
    account.user = .init(name: "placeholder_user")
    account.replaceToken(.init(token: "placeholder-bearer-token", expiration: 3600, lastRefresh: Date()))
    return account
  }

  private func makeSession(handler: @escaping @Sendable (URLRequest) -> RouteRefusalProtocol.Response) -> Session {
    RouteRefusalProtocol.requests.withLock { $0 = [] }
    RouteRefusalProtocol.handler.withLock { $0 = handler }
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [RouteRefusalProtocol.self]
    return Session(configuration: configuration)
  }

  @Test func json403DoesNotFallbackToAlternateRoutes() async {
    let account = webAccount()
    let session = makeSession { _ in
      .init(
        statusCode: 403,
        contentType: "application/json; charset=UTF-8",
        body: Data(#"{"reason":"private","message":"Forbidden","error":403}"#.utf8),
      )
    }
    let api = RedditAPI(session: session, routeHealth: WebSessionRouteHealth())
    let result = await api.fetchSubPosts(.subreddit("privateonly"), limit: 10, sort: .hot, account: account)
    #expect(result.failure == .status(403))
    #expect(RouteRefusalProtocol.requests.withLock(\.count) == 1)
  }

  @Test func htmlLoginRedirectTriggersFallback() async {
    let account = webAccount()
    let emptyListing = Data(#"{"kind":"Listing","data":{"children":[],"after":null}}"#.utf8)
    let session = makeSession { request in
      if request.url?.host == "oauth.reddit.com" {
        return .init(
          url: URL(string: "https://old.reddit.com/login?dest=%2Fr%2Fswift"),
          statusCode: 200,
          contentType: "text/html; charset=UTF-8",
          body: Data("<html><body>Log in</body></html>".utf8),
        )
      }
      return .init(statusCode: 200, contentType: "application/json", body: emptyListing)
    }
    let api = RedditAPI(session: session, routeHealth: WebSessionRouteHealth())
    let result = await api.fetchSubPosts(.subreddit("swift"), limit: 10, sort: .hot, account: account)
    #expect(result.value != nil)
    let hosts = RouteRefusalProtocol.requests.withLock { $0.compactMap { $0.url?.host } }
    #expect(hosts == ["oauth.reddit.com", "oauth.reddit.com", "www.reddit.com"])
  }

  @Test func anHTMLPageInsteadOfJSONTriesTheNextHost() async {
    let account = webAccount()
    let info = Data(#"{"kind":"Listing","data":{"children":[],"after":null}}"#.utf8)
    let session = makeSession { request in
      if request.url?.host == "oauth.reddit.com" {
        return .init(statusCode: 200, contentType: "text/html; charset=utf-8", body: Data("<!DOCTYPE html><html><body>Reddit</body></html>".utf8))
      }
      return .init(statusCode: 200, contentType: "application/json", body: info)
    }
    let api = RedditAPI(session: session, routeHealth: WebSessionRouteHealth())
    let things = await api.fetchInfoThings(fullnames: ["t3_placeholder"], subredditNames: [], account: account)
    #expect(things.value != nil)
    let urls = RouteRefusalProtocol.requests.withLock { $0.compactMap(\.url) }
    #expect(urls.map(\.host) == ["oauth.reddit.com", "www.reddit.com"])
    #expect(urls.first?.path == "/api/info.json")
    #expect(urls.last?.path == "/api/info/.json")
  }

  @Test func anHTMLPageWithACharacterSplitAtTheReadLimitIsStillARefusal() throws {
    var page = "<html><body><p>"
    while page.utf8.count % 4 != 1 {
      page += "x"
    }
    let body = Data((page + String(repeating: "😀", count: 100) + "</p></body></html>").utf8)
    #expect(String(bytes: body.prefix(256), encoding: .utf8) == nil)
    let url = try #require(URL(string: "https://oauth.reddit.com/api/info.json"))
    let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"]))
    #expect(WebSessionRouteHealth.isRouteRefusal(response: response, data: body))
  }

  private static func listing(modhash: String) -> Data {
    Data(#"{"kind": "Listing", "data": {"after": null, "dist": 0, "modhash": "\#(modhash)", "geo_filter": "", "children": []}}"#.utf8)
  }

  @Test func aSignedOutAnswerToTheSessionCookieTriesTheNextHost() async {
    let account = webAccount()
    let session = makeSession { request in
      .init(statusCode: 200, contentType: "application/json", body: Self.listing(modhash: request.url?.host == "oauth.reddit.com" ? "" : "placeholder-modhash"))
    }
    let api = RedditAPI(session: session, routeHealth: WebSessionRouteHealth())
    let things = await api.fetchInfoThings(fullnames: ["t3_placeholder"], subredditNames: [], account: account)
    #expect(things.value != nil)
    let hosts = RouteRefusalProtocol.requests.withLock { $0.compactMap { $0.url?.host } }
    #expect(hosts == ["oauth.reddit.com", "www.reddit.com"])
  }

  @Test func signedOutEverywhereFailsInsteadOfShowingSignedOutContent() async {
    let account = webAccount()
    let session = makeSession { _ in .init(statusCode: 200, contentType: "application/json", body: Self.listing(modhash: "")) }
    let api = RedditAPI(session: session, routeHealth: WebSessionRouteHealth())
    let things = await api.fetchInfoThings(fullnames: ["t3_placeholder"], subredditNames: [], account: account)
    #expect(things.failure == .refused)
    let hosts = RouteRefusalProtocol.requests.withLock { $0.compactMap { $0.url?.host } }
    #expect(hosts == ["oauth.reddit.com", "www.reddit.com", "old.reddit.com"])
  }

  @Test func bearerRequestsDontJudgeTheModhash() async {
    let account = RedditCredential(apiAppID: "placeholder-client-id", accessToken: "placeholder-access-token", refreshToken: "placeholder-grant", expiration: 3600, lastRefresh: Date(), userName: "placeholder_user")
    let session = makeSession { _ in .init(statusCode: 200, contentType: "application/json", body: Self.listing(modhash: "")) }
    let api = RedditAPI(session: session, routeHealth: WebSessionRouteHealth())
    let things = await api.fetchInfoThings(fullnames: ["t3_placeholder"], subredditNames: [], account: account)
    #expect(things.value != nil)
    #expect(RouteRefusalProtocol.requests.withLock(\.count) == 1)
  }

  @Test func readsTheModhashOnlyFromAListingHead() {
    #expect(WebSessionRouteHealth.isSignedOutListing(Self.listing(modhash: "")))
    #expect(!WebSessionRouteHealth.isSignedOutListing(Self.listing(modhash: "placeholder-modhash")))
    #expect(WebSessionRouteHealth.isSignedOutListing(Data(#"[{"kind": "Listing", "data": {"after": null, "modhash": "", "children": []}}]"#.utf8)))
    #expect(!WebSessionRouteHealth.isSignedOutListing(Data(#"{"kind": "Listing", "data": {"after": null, "children": []}}"#.utf8)))
    #expect(!WebSessionRouteHealth.isSignedOutListing(Data(#"{"json": {"errors": [], "data": {"modhash": ""}}}"#.utf8)))
    #expect(!WebSessionRouteHealth.isSignedOutListing(nil))
  }

  @Test func aCharacterSplitAtTheHeadsEdgeStillReadsAsSignedOut() {
    var head = #"{"kind": "Listing", "data": {"modhash": "", "children": [{"data": {"title": ""#
    while head.utf8.count % 4 != 1 {
      head += "x"
    }
    let body = Data((head + String(repeating: "😀", count: 200) + #""}}]}}"#).utf8)
    #expect(String(bytes: body.prefix(512), encoding: .utf8) == nil)
    #expect(String(bytes: body.prefix(256), encoding: .utf8) == nil)
    #expect(WebSessionRouteHealth.isSignedOutListing(body))
  }

  @Test func classifiesA200ByWhatItHolds() throws {
    func response(_ contentType: String) throws -> HTTPURLResponse {
      let url = try #require(URL(string: "https://oauth.reddit.com/api/info"))
      return try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": contentType]))
    }

    #expect(try WebSessionRouteHealth.isRouteRefusal(response: response("text/html"), data: Data("  <body class=theme-beta>".utf8)))
    #expect(try WebSessionRouteHealth.isRouteRefusal(response: response("application/octet-stream"), data: Data("<html></html>".utf8)))
    #expect(try WebSessionRouteHealth.isRouteRefusal(response: response("text/html"), data: nil))
    #expect(try !WebSessionRouteHealth.isRouteRefusal(response: response("text/html"), data: Data(#"{"kind":"Listing"}"#.utf8)))
    #expect(try !WebSessionRouteHealth.isRouteRefusal(response: response("application/json"), data: Data("[]".utf8)))
    #expect(try !WebSessionRouteHealth.isRouteRefusal(response: response("application/json"), data: Data()))
  }

  @Test func failedProbeAfterCooldownReCoolsImmediately() {
    let clock = Clock()
    let health = WebSessionRouteHealth(now: { clock.now })
    let account = UUID()
    let pattern = "/r/*/hot"
    for _ in 0 ..< WebSessionRouteHealth.blockThreshold {
      health.recordBlock(account: account, pattern: pattern, route: .oauthBearer)
    }
    #expect(health.isCoolingDown(account: account, pattern: pattern, route: .oauthBearer))

    clock.advance(WebSessionRouteHealth.baseCooldown + 1)
    #expect(!health.isCoolingDown(account: account, pattern: pattern, route: .oauthBearer))

    health.recordBlock(account: account, pattern: pattern, route: .oauthBearer)
    #expect(health.isCoolingDown(account: account, pattern: pattern, route: .oauthBearer))
  }

  @Test func json403WithHTMLHeaderAndBodyless403DoNotFallback() async {
    let account = webAccount()
    let jsonWithHTMLHeader = makeSession { _ in
      .init(
        statusCode: 403,
        contentType: "text/html; charset=UTF-8",
        body: Data(#"{"reason":"private","message":"Forbidden","error":403}"#.utf8),
      )
    }
    let api1 = RedditAPI(session: jsonWithHTMLHeader, routeHealth: WebSessionRouteHealth())
    #expect(await api1.fetchSubPosts(.subreddit("privateonly"), limit: 10, sort: .hot, account: account).failure == .status(403))
    #expect(RouteRefusalProtocol.requests.withLock(\.count) == 1)

    let bodyless403 = makeSession { _ in
      .init(statusCode: 403, contentType: "text/plain", body: Data())
    }
    let api2 = RedditAPI(session: bodyless403, routeHealth: WebSessionRouteHealth())
    #expect(await api2.fetchSubPosts(.subreddit("privateonly"), limit: 10, sort: .hot, account: account).failure == .status(403))
    #expect(RouteRefusalProtocol.requests.withLock(\.count) == 1)
  }

  @Test func aFailedRequestSaysWhy() async throws {
    let account = webAccount()
    let answer = Mutex<(status: Int, body: String)>((403, #"{"reason":"gated","message":"Forbidden","interstitial_warning_message":"This community requires age verification."}"#))
    let session = makeSession { _ in
      let answer = answer.withLock { $0 }
      return .init(statusCode: answer.status, contentType: "application/json", body: Data(answer.body.utf8))
    }
    let api = RedditAPI(session: session, routeHealth: WebSessionRouteHealth())
    func openPost() async -> RequestFailure? {
      if case let .failure(failure) = await api.fetchPost(subreddit: "gatedtest", postID: "abc", account: account) {
        return failure
      }
      return nil
    }

    let gated = try #require(await openPost())
    guard case let .gated(warning) = gated else {
      Issue.record("Expected a content warning, got \(gated)")
      return
    }
    #expect(warning.message == "This community requires age verification.")
    #expect(warning.webURL == URL(string: "https://www.reddit.com/r/gatedtest/"))
    #expect(RouteRefusalProtocol.requests.withLock(\.count) == 1)

    answer.withLock { $0 = (403, #"{"reason":"private","message":"Forbidden","error":403}"#) }
    let denied = try #require(await openPost())
    #expect(denied == .status(403))
    #expect(!denied.retryCanWork)
    #expect(denied.explanation != nil)

    answer.withLock { $0 = (400, "{}") }
    let other = try #require(await openPost())
    #expect(other == .status(400))
    #expect(other.retryCanWork)

    answer.withLock { $0 = (429, "{}") }
    guard case .rateLimited(until: .some) = await openPost() else {
      Issue.record("Expected the rate limit")
      return
    }
    let sent = RouteRefusalProtocol.requests.withLock(\.count)
    guard case .rateLimited(until: .some) = await openPost() else {
      Issue.record("Expected the rate limit without another request")
      return
    }
    #expect(RouteRefusalProtocol.requests.withLock(\.count) == sent)
  }

  private static let warningPage = """
  <html><body>
  <form method="post" action="https://old.reddit.com/logout"><input type="hidden" name="uh" value="placeholder-modhash"></form>
  <form class="pretty-form" action="" method="post">
  <input type="hidden" name="uh" value="placeholder-modhash"><input type="hidden" name="sr_name" value="GatedTest" />
  <input type="hidden" name="dest" value="https://old.reddit.com/r/GatedTest/?a=1&amp;b=2" />
  <button type="submit" name="accept" value="no">no thank you</button>
  <button type="submit" name="accept" value="yes">continue</button>
  </form></body></html>
  """

  @Test func readsOnlyTheWarningFormForThatCommunity() throws {
    let url = try #require(RedditAPI.contentWarningURL(for: "gatedtest"))
    #expect(url.absoluteString == "https://old.reddit.com/gated?dest=https%3A%2F%2Fold%2Ereddit%2Ecom%2Fr%2Fgatedtest%2F")
    #expect(RedditAPI.contentWarningURL(for: "../other") == nil)
    func form(_ html: String, _ subreddit: String = "gatedtest") -> ContentWarningForm? {
      ContentWarningForm(html: html, pageURL: url, subreddit: subreddit)
    }
    let read = try #require(form(Self.warningPage))
    #expect(read.url == url)
    #expect(read.fields == ["uh": "placeholder-modhash", "sr_name": "GatedTest", "dest": "https://old.reddit.com/r/GatedTest/?a=1&b=2", "accept": "yes"])
    #expect(form(Self.warningPage, "other") == nil)
    #expect(form(Self.warningPage.replacingOccurrences(of: "value=\"yes\"", with: "value=\"maybe\"")) == nil)
    #expect(form("<html><form method=\"post\" action=\"/post/login\"><input name=\"user\"></form></html>") == nil)
    func action(_ action: String) -> URL? {
      form(Self.warningPage.replacingOccurrences(of: "action=\"\"", with: "action=\"\(action)\""))?.url
    }
    #expect(action("/gated?dest=x&amp;y=1") == URL(string: "https://old.reddit.com/gated?dest=x&y=1"))
    #expect(action("https://example.com/gated") == nil)
    #expect(action("http://old.reddit.com/gated") == nil)
  }

  private func acceptWarning(as account: RedditCredential? = nil, page: RouteRefusalProtocol.Response, answer: RouteRefusalProtocol.Response? = nil) async -> (result: Result<Void, RequestFailure>, requests: [URLRequest]) {
    let session = makeSession { request in
      request.httpMethod == "POST" ? answer ?? .init(statusCode: 500, contentType: "text/html", body: Data()) : page
    }
    let api = RedditAPI(session: session, routeHealth: WebSessionRouteHealth())
    let result = await api.acceptContentWarning(for: "gatedtest", account: account ?? webAccount())
    return (result, RouteRefusalProtocol.requests.withLock { $0 })
  }

  private static func redirect(_ location: String) -> RouteRefusalProtocol.Response {
    .init(statusCode: 302, contentType: "text/html", body: Data(), location: location)
  }

  private static let warning = RouteRefusalProtocol.Response(statusCode: 403, contentType: "text/html; charset=UTF-8", body: Data(warningPage.utf8))

  @Test func continuingSendsRedditsFormAsTheAccount() async {
    let (result, requests) = await acceptWarning(page: Self.warning, answer: Self.redirect("https://old.reddit.com/r/GatedTest/"))
    #expect(result.failure == nil)
    #expect(requests.map(\.httpMethod) == ["GET", "POST"])
    #expect(requests.allSatisfy { $0.url?.host == "old.reddit.com" && $0.url?.path == "/gated" })
    #expect(requests.allSatisfy { $0.value(forHTTPHeaderField: "Cookie") == "reddit_session=placeholder-cookie" && $0.value(forHTTPHeaderField: "Authorization") == nil })
    #expect(requests.last?.value(forHTTPHeaderField: "Origin") == "https://old.reddit.com")
  }

  @Test func aWarningAlreadyAcceptedSendsNoForm() async {
    let (result, requests) = await acceptWarning(page: Self.redirect("/r/gatedtest/"))
    #expect(result.failure == nil)
    #expect(requests.count == 1)
  }

  @Test func anythingButTheWarningFormSendsNothingAndFails() async {
    let login = await acceptWarning(page: Self.redirect("https://old.reddit.com/login/?dest=x"))
    #expect(login.result.failure == .notSignedIn)
    #expect(login.requests.count == 1)
    let elsewhere = await acceptWarning(page: Self.redirect("https://example.com/r/gatedtest/"))
    #expect(elsewhere.result.failure == .unreadable)
    #expect(elsewhere.requests.count == 1)
    let otherPage = await acceptWarning(page: .init(statusCode: 200, contentType: "text/html", body: Data("<html></html>".utf8)))
    #expect(otherPage.result.failure == .unreadable)
    #expect(otherPage.requests.count == 1)
  }

  @Test func aRefusedFormFails() async {
    let refused = await acceptWarning(page: Self.warning, answer: .init(statusCode: 403, contentType: "text/html", body: Data("no".utf8)))
    #expect(refused.result.failure == .status(403))
    let signedOut = await acceptWarning(page: Self.warning, answer: Self.redirect("https://www.reddit.com/login"))
    #expect(signedOut.result.failure == .notSignedIn)
  }

  @MainActor
  @Test func remembersAnAcceptedWarningPerAccount() {
    let accepted = AcceptedContentWarnings()
    let account = ScreenAccount(webAccount())
    accepted.insert("GatedTest", for: account)
    #expect(accepted.contains("gatedtest", for: account))
    #expect(!accepted.contains("other", for: account))
    #expect(!accepted.contains("gatedtest", for: ScreenAccount(.web("reddit_session=other-placeholder-cookie"))))
    #expect(!accepted.contains("gatedtest", for: nil))
  }

  @Test func anAPIKeyAccountCantAcceptAWarningInTheApp() async {
    let account = RedditCredential(apiAppID: "placeholder-client-id", accessToken: "placeholder-access-token", refreshToken: "placeholder-grant", expiration: 3600, lastRefresh: Date(), userName: "placeholder_user")
    let (result, requests) = await acceptWarning(as: account, page: Self.warning)
    #expect(result.failure == .notSignedIn)
    #expect(requests.isEmpty)
  }

  @Test func anAccountWithoutASignInFailsAsNotSignedIn() async {
    let session = makeSession { _ in .init(statusCode: 200, contentType: "application/json", body: Data("{}".utf8)) }
    let api = RedditAPI(session: session, routeHealth: WebSessionRouteHealth())
    var account = webAccount()
    account.signOut()
    #expect(await api.fetchSubPosts(.subreddit("example"), limit: 10, account: account).failure == .notSignedIn)
    #expect(RouteRefusalProtocol.requests.withLock(\.count) == 0)
  }

  @Test(arguments: [false, true]) func aSubscriptionListWithAnUnreadableEntryFails(unreadable: Bool) async {
    let children = #"{"kind":"t5","data":{"name":"t5_a","display_name":"placeholder_sub","public_description":"","url":"/r/placeholder_sub/"}}"# + (unreadable ? #",{"kind":"t5","data":{"name":7}}"# : "")
    let session = makeSession { _ in
      .init(statusCode: 200, contentType: "application/json", body: Data(#"{"kind":"Listing","data":{"modhash":"placeholder-modhash","children":[\#(children)]}}"#.utf8))
    }
    let api = RedditAPI(session: session, routeHealth: WebSessionRouteHealth())
    let subs = await api.fetchAllSubs(account: webAccount())
    if unreadable {
      #expect(subs.failure == .unreadable)
    } else {
      #expect(subs.value?.map(\.display_name) == ["placeholder_sub"])
    }
  }

  @Test(.timeLimit(.minutes(1))) func aSubscriptionListThatRepeatsAPageFails() async {
    let session = makeSession { _ in
      .init(statusCode: 200, contentType: "application/json", body: Data(#"{"kind":"Listing","data":{"after":"t5_a","children":[]}}"#.utf8))
    }
    let api = RedditAPI(session: session, routeHealth: WebSessionRouteHealth())
    #expect(await api.fetchAllSubs(account: webAccount()).failure == .unreadable)
    #expect(RouteRefusalProtocol.requests.withLock(\.count) == 2)
  }

  @MainActor
  @Test func aPostPageKeepsTheReasonItsCommentsFailed() async throws {
    let warning = try #require(GatedSubredditWarning(answer: Data(#"{"reason":"gated"}"#.utf8), requestURL: "https://www.reddit.com/r/example/comments/abc.json"))
    let post = Post(id: "abc", subreddit: "example")
    let result = await post.refreshPost(account: webAccount(), subreddit: "example", surface: .fixture(), prefetched: Task { .failure(.gated(warning)) })
    #expect(result.failure == .gated(warning))
  }

  @Test func userDataDecodesSuspensionExpiration() throws {
    let payload = #"{"id":"u1","name":"placeholder","is_suspended":true,"suspension_expiration_utc":1900000000}"#
    let user = try JSONDecoder().decode(UserData.self, from: Data(payload.utf8))
    #expect(user.is_suspended == true)
    #expect(user.suspension_expiration_utc == 1_900_000_000)
  }
}
