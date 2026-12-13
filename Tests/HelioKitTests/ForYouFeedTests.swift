import Alamofire
import Foundation
import Synchronization
import Testing
@testable import HelioKit

private class ForYouProtocol: URLProtocol, @unchecked Sendable {
  static let requests = Mutex<[URLRequest]>([])
  static let html = Mutex("")
  static let infoBody = Mutex(Data())

  override class func canInit(with _: URLRequest) -> Bool {
    true
  }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest {
    request
  }

  override func startLoading() {
    Self.requests.withLock { $0.append(request) }
    let isFeed = request.url?.path == "/svc/shreddit/feeds/interest-home-feed"
    let body = isFeed ? Data(Self.html.withLock { $0 }.utf8) : Self.infoBody.withLock { $0 }
    let contentType = isFeed ? "text/vnd.reddit.partial+html; charset=utf-8" : "application/json"
    let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": contentType])!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: body)
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}
}

@Suite(.serialized)
struct ForYouFeedTests {
  private static func postTag(_ id: String, extra: String = "") -> String {
    #"<shreddit-post data-ks-item class="block relative" permalink="/r/example/comments/\#(id)/placeholder/" \#(extra) id="t3_\#(id)" post-title="Placeholder" subreddit-id="t5_placeholder">"#
      + #"<shreddit-post-overflow-menu post-id="t3_overflow\#(id)" author-id="t2_placeholder"></shreddit-post-overflow-menu></shreddit-post>"#
  }

  private static let nextLink = #"<faceplate-partial src="/svc/shreddit/feeds/interest-home-feed?after=dDNfYw%3D%3D&amp;distance=4" loading="lazy"></faceplate-partial>"#

  private static func page(signedIn: Bool = true, hasMore: Bool = true) -> String {
    [
      #"<faceplate-loader name="InterestHomeFeed"></faceplate-loader>"#,
      postTag("a", extra: signedIn ? "user-logged-in" : ""),
      #"<shreddit-ad-post id="t3_ad" promoted></shreddit-ad-post>"#,
      postTag("b", extra: signedIn ? "user-logged-in" : ""),
      postTag("p", extra: "is-promoted"),
      postTag("a"),
      postTag("c", extra: signedIn ? "user-logged-in" : ""),
      hasMore ? nextLink : "",
    ].joined(separator: "\n")
  }

  private func webAccount() -> RedditCredential {
    var account = RedditCredential()
    account.signInMethod = .webSession
    account.webSessionCookies = "reddit_session=placeholder-cookie"
    account.userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15"
    account.userName = "placeholder_user"
    account.accessToken = RedditCredential.AccessToken(token: "placeholder-bearer-token", expiration: 3600, lastRefresh: Date())
    return account
  }

  private func apiKeyAccount() -> RedditCredential {
    RedditCredential(apiAppID: "placeholder-client-id", accessToken: "placeholder-access-token", refreshToken: "placeholder-grant", expiration: 3600, lastRefresh: Date(), userName: "placeholder_user")
  }

  private func postJSON(_ id: String, hidden: Bool = false) throws -> [String: Any] {
    var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    json["id"] = id
    json["name"] = "t3_\(id)"
    json["hidden"] = hidden
    return ["kind": "t3", "data": json]
  }

  private func session(html: String, info: [[String: Any]]) throws -> Session {
    ForYouProtocol.requests.withLock { $0 = [] }
    ForYouProtocol.html.withLock { $0 = html }
    let body = try JSONSerialization.data(withJSONObject: ["kind": "Listing", "data": ["children": info, "after": NSNull()]])
    ForYouProtocol.infoBody.withLock { $0 = body }
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [ForYouProtocol.self]
    return Session(configuration: configuration)
  }

  @Test func parserKeepsFeedOrderAndLeavesOutAdsPromotedPostsAndRepeats() {
    let page = RedditAPI.parseForYouPage(Self.page())
    #expect(page.postIDs == ["t3_a", "t3_b", "t3_c"])
    #expect(page.nextCursor == "t3_c")
    #expect(page.signedIn)
  }

  @Test func aTitleSayingPromotedDoesNotHideThePost() {
    let html = Self.postTag("t", extra: #"post-title="I got promoted today" user-logged-in"#)
    #expect(RedditAPI.parseForYouPage(html).postIDs == ["t3_t"])
  }

  @Test func theCursorComesFromRedditsNextLink() {
    let promotedLast = Self.postTag("a", extra: "user-logged-in") + Self.postTag("p", extra: "is-promoted")
    let link = #"<faceplate-partial src="/svc/shreddit/feeds/interest-home-feed?after=dDNfcA%3D%3D&amp;distance=2"></faceplate-partial>"#
    #expect(RedditAPI.parseForYouPage(promotedLast + link).nextCursor == "t3_p")
    let unreadable = #"<faceplate-partial src="/svc/shreddit/feeds/interest-home-feed?after=not-base64"></faceplate-partial>"#
    #expect(RedditAPI.parseForYouPage(promotedLast + unreadable).nextCursor == "t3_a")
  }

  @Test func aClosingBracketInsideATitleDoesntEndTheTag() {
    let kept = #"<shreddit-post post-title="a > b" id="t3_k"></shreddit-post>"#
    let promoted = #"<shreddit-post post-title="x > y" id="t3_p" is-promoted></shreddit-post>"#
    #expect(RedditAPI.parseForYouPage(kept + promoted).postIDs == ["t3_k"])
  }

  @Test func signInIsReadFromThePostAttributesNotTheirText() {
    let signedOut = Self.postTag("t", extra: #"post-title="Understanding user-logged-in state" data-note="a > user-logged-in""#) + #"<p>body mentions user-logged-in</p>"#
    #expect(!RedditAPI.parseForYouPage(signedOut).signedIn)
    #expect(RedditAPI.parseForYouPage(Self.postTag("t", extra: #"post-title="x" user-logged-in"#)).signedIn)
    #expect(RedditAPI.parseForYouPage(#"<shreddit-app class="feed" user-logged-in>"# + Self.postTag("t")).signedIn)
    #expect(RedditAPI.parseForYouPage(#"<shreddit-app user-logged-in="true">"#).signedIn)
  }

  @Test func parserSeesTheLastPageAndASignedOutResponse() {
    let page = RedditAPI.parseForYouPage(Self.page(signedIn: false, hasMore: false))
    #expect(page.postIDs == ["t3_a", "t3_b", "t3_c"])
    #expect(page.nextCursor == nil)
    #expect(!page.signedIn)
    #expect(RedditAPI.parseForYouPage("").postIDs.isEmpty)
  }

  @Test func loadsThePageWithTheWebSessionThenThePostsInFeedOrder() async throws {
    let account = webAccount()
    let api = try RedditAPI(session: session(html: Self.page(), info: [postJSON("c"), postJSON("a"), postJSON("b", hidden: true)]), routeHealth: WebSessionRouteHealth(), currentAccount: { account })
    let result = try #require(await api.fetchForYouPosts(after: "t3_z"))

    let ids = result.0?.compactMap { child -> String? in
      if case let .first(post) = child.data {
        return post.id
      }
      return nil
    }
    #expect(ids == ["a", "c"])
    #expect(result.1 == "t3_c")

    let requests = ForYouProtocol.requests.withLock { $0 }
    #expect(requests.count == 2)
    let feed = try #require(requests.first)
    let url = try #require(feed.url)
    #expect(url.host == "www.reddit.com")
    #expect(url.path == "/svc/shreddit/feeds/interest-home-feed")
    let query = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    #expect(query["feed"] == "for-you")
    #expect(query["render-mode"] == "partial")
    #expect(query["after"] == Data("t3_z".utf8).base64EncodedString())
    #expect(feed.value(forHTTPHeaderField: "Cookie") == "reddit_session=placeholder-cookie")
    #expect(feed.value(forHTTPHeaderField: "Authorization") == nil)

    let info = try #require(requests.last?.url)
    #expect(info.host == "oauth.reddit.com")
    #expect(info.path == "/api/info.json")
    #expect(URLComponents(url: info, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "id" }?.value == "t3_a,t3_b,t3_c")
  }

  @Test func aPageOfOnlyHiddenPostsCountsThemAsHidden() async throws {
    let account = webAccount()
    let api = try RedditAPI(session: session(html: Self.page(), info: [postJSON("a", hidden: true), postJSON("b", hidden: true), postJSON("c", hidden: true)]), routeHealth: WebSessionRouteHealth(), currentAccount: { account })
    let visibility = PostVisibility()
    let result = try #require(await api.fetchForYouPosts(visibility: visibility))
    #expect(result.0?.isEmpty == true)
    #expect(result.1 == "t3_c")
    #expect(visibility.tally.count == 3)
  }

  @Test func anEmptyPostLookupFailsInsteadOfEndingTheFeed() async throws {
    let account = webAccount()
    let api = try RedditAPI(session: session(html: Self.page(), info: []), routeHealth: WebSessionRouteHealth(), currentAccount: { account })
    #expect(await api.fetchForYouPosts() == nil)
  }

  @Test func theLastPageHasNoCursor() async throws {
    let account = webAccount()
    let api = try RedditAPI(session: session(html: Self.page(hasMore: false), info: [postJSON("a")]), routeHealth: WebSessionRouteHealth(), currentAccount: { account })
    let result = try #require(await api.fetchForYouPosts())
    #expect(result.0?.count == 1)
    #expect(result.1 == nil)
  }

  @Test func aSignedOutPageFailsInsteadOfShowingGenericPosts() async throws {
    let account = webAccount()
    let api = try RedditAPI(session: session(html: Self.page(signedIn: false), info: [postJSON("a")]), routeHealth: WebSessionRouteHealth(), currentAccount: { account })
    let result = await api.fetchForYouPosts()
    #expect(result == nil)
    let requests = ForYouProtocol.requests.withLock { $0 }
    #expect(requests.count == 1)
  }

  @Test func aPageWithoutPostsFailsInsteadOfEndingTheFeed() async throws {
    let account = webAccount()
    let api = try RedditAPI(session: session(html: "<div user-logged-in></div>", info: []), routeHealth: WebSessionRouteHealth(), currentAccount: { account })
    let result = await api.fetchForYouPosts()
    #expect(result == nil)
    let requests = ForYouProtocol.requests.withLock { $0 }
    #expect(requests.count == 1)
  }

  @Test func apiKeyAccountsDontAskForIt() async throws {
    let account = apiKeyAccount()
    let api = try RedditAPI(session: session(html: Self.page(), info: []), routeHealth: WebSessionRouteHealth(), currentAccount: { account })
    let result = await api.fetchForYouPosts()
    #expect(result == nil)
    #expect(!RedditAPI.supportsForYou(account))
    #expect(RedditAPI.supportsForYou(webAccount()))
    let requests = ForYouProtocol.requests.withLock { $0 }
    #expect(requests.isEmpty)
  }
}
