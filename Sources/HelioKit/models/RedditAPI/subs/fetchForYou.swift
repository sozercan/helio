import Foundation

extension RedditAPI {
  static let forYouURL = "\(redditWWWApiURLBase)/svc/shreddit/feeds/interest-home-feed"
  static let forYouHost = "www.reddit.com"

  static func supportsForYou(_ credential: RedditCredential?) -> Bool {
    credential?.isWebSession == true
  }

  struct ForYouPage: Equatable {
    let postIDs: [String]
    let hasMore: Bool
    let signedIn: Bool
  }

  private static let forYouPostTag = try? NSRegularExpression(pattern: #"<shreddit-post\s([^>]*)>"#)
  private static let forYouPostID = try? NSRegularExpression(pattern: #"(?:^|\s)id="(t3_[a-z0-9]+)""#)
  private static let forYouPromoted = try? NSRegularExpression(pattern: #"(?:^|\s)(?:promoted|is-promoted)(?:[\s=]|$)"#)

  static func parseForYouPage(_ html: String) -> ForYouPage {
    guard let forYouPostTag, let forYouPostID, let forYouPromoted else {
      return ForYouPage(postIDs: [], hasMore: false, signedIn: false)
    }
    let text = html as NSString
    var ids: [String] = []
    var seen: Set<String> = []
    for match in forYouPostTag.matches(in: html, range: NSRange(location: 0, length: text.length)) {
      let body = text.substring(with: match.range(at: 1))
      let whole = NSRange(location: 0, length: (body as NSString).length)
      let attributeNames = body.replacingOccurrences(of: #""[^"]*""#, with: "\"\"", options: .regularExpression)
      guard forYouPromoted.firstMatch(in: attributeNames, range: NSRange(location: 0, length: (attributeNames as NSString).length)) == nil,
            let idMatch = forYouPostID.firstMatch(in: body, range: whole)
      else { continue }
      let id = (body as NSString).substring(with: idMatch.range(at: 1))
      if seen.insert(id).inserted {
        ids.append(id)
      }
    }
    return ForYouPage(
      postIDs: ids,
      hasMore: html.contains("interest-home-feed?after="),
      signedIn: html.contains(" user-logged-in"),
    )
  }

  func fetchForYouPosts(after: String? = nil, altCredential: RedditCredential? = nil) async -> ([ListingChild<Either<PostData, CommentData>>]?, String?)? {
    let account = if let altCredential {
      altCredential
    } else {
      await captureAccount()
    }
    guard let account, Self.supportsForYou(account) else { return nil }
    let params = FetchForYouPayload(after: after.map { Data($0.utf8).base64EncodedString() })
    guard case let .success(html) = await doRequest(
      Self.forYouURL,
      method: .get,
      params: params,
      paramsLocation: .queryString,
      altCredential: account,
      webSessionAuth: .cookie(host: Self.forYouHost),
    ) else { return nil }

    let page = Self.parseForYouPage(html)
    guard !page.postIDs.isEmpty, page.signedIn, let things = await fetchInfoThings(fullnames: page.postIDs, subredditNames: [], account: account) else { return nil }

    var posts: [String: PostData] = [:]
    for case let .post(post) in things where !post.hidden {
      posts["t3_\(post.id)"] = post
    }
    let children = page.postIDs.compactMap { posts[$0] }.map { ListingChild<Either<PostData, CommentData>>(kind: "t3", data: .first($0)) }
    return (children, page.hasMore ? page.postIDs.last : nil)
  }

  struct FetchForYouPayload: Encodable {
    var after: String?
    var feed = "for-you"
    var renderMode = "partial"

    enum CodingKeys: String, CodingKey {
      case after, feed
      case renderMode = "render-mode"
    }
  }
}
