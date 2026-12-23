import Alamofire
import Foundation
import os

extension RedditAPI {
  static let forYouURL = "\(redditWWWApiURLBase)/svc/shreddit/feeds/interest-home-feed"
  static let forYouHost = "www.reddit.com"
  private static let forYouLogger = Logger(subsystem: "com.sertacozercan.helio", category: "ForYou")

  static func supportsForYou(_ credential: RedditCredential?) -> Bool {
    credential?.isWebSession == true
  }

  struct ForYouPage: Equatable {
    let postIDs: [String]
    let nextCursor: String?
    let signedIn: Bool
  }

  private static let forYouPostTag = try? NSRegularExpression(pattern: #"<shreddit-post\s((?:[^>"]|"[^"]*")*)>"#)
  private static let forYouPostID = try? NSRegularExpression(pattern: #"(?:^|\s)id="(t3_[a-z0-9]+)""#)
  private static let forYouPromoted = try? NSRegularExpression(pattern: #"(?:^|\s)(?:promoted|is-promoted)(?:[\s=]|$)"#)
  private static let forYouNextAfter = try? NSRegularExpression(pattern: #"interest-home-feed\?after=([^&"'\s]+)"#)
  private static let forYouLoggedIn = try? NSRegularExpression(pattern: #"<[a-zA-Z][\w-]*(?:\s+[^\s=>"'/]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>"']+))?)*?\s+user-logged-in(?:[\s=/>])"#)

  static func parseForYouPage(_ html: String) -> ForYouPage {
    guard let forYouPostTag, let forYouPostID, let forYouPromoted, let forYouNextAfter, let forYouLoggedIn else {
      return ForYouPage(postIDs: [], nextCursor: nil, signedIn: false)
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
    let nextCursor: String? = if let next = forYouNextAfter.firstMatch(in: html, range: NSRange(location: 0, length: text.length)) {
      decodeForYouCursor(text.substring(with: next.range(at: 1))) ?? ids.last
    } else {
      nil
    }
    return ForYouPage(
      postIDs: ids,
      nextCursor: nextCursor,
      signedIn: forYouLoggedIn.firstMatch(in: html, range: NSRange(location: 0, length: text.length)) != nil,
    )
  }

  static func decodeForYouCursor(_ raw: String) -> String? {
    guard let encoded = raw.removingPercentEncoding,
          let data = Data(base64Encoded: encoded),
          let id = String(bytes: data, encoding: .utf8),
          ThingID(fullname: id)?.kind == .post
    else { return nil }
    return id
  }

  func fetchForYouPosts(after: String? = nil, altCredential: RedditCredential? = nil, visibility: PostVisibility? = nil) async -> ([ListingChild<Either<PostData, CommentData>>]?, String?)? {
    let account = if let altCredential {
      altCredential
    } else {
      await captureAccount()
    }
    guard let account, Self.supportsForYou(account) else { return nil }
    let params = FetchForYouPayload(after: after.map { Data($0.utf8).base64EncodedString() })
    let html: String
    switch await doRequest(
      Self.forYouURL,
      method: .get,
      params: params,
      paramsLocation: .queryString,
      altCredential: account,
      webSessionAuth: .cookie(host: Self.forYouHost),
    ) {
    case let .success(body):
      html = body
    case let .failure(error):
      Self.forYouLogger.error("For You page failed: status \(error.responseCode ?? -1, privacy: .public) \(error.logKind, privacy: .public)")
      return nil
    }

    let page = Self.parseForYouPage(html)
    Self.forYouLogger.info("For You page: \(html.utf8.count, privacy: .public) bytes, \(page.postIDs.count, privacy: .public) posts, signedIn \(page.signedIn, privacy: .public), more \(page.nextCursor != nil, privacy: .public)")
    guard !page.postIDs.isEmpty, page.signedIn else { return nil }
    guard let things = await fetchInfoThings(fullnames: page.postIDs, subredditNames: [], account: account) else {
      Self.forYouLogger.error("For You posts failed to load from /api/info")
      return nil
    }

    var posts: [ThingID: PostData] = [:]
    var hiddenCount = 0
    for case let .post(post) in things {
      if post.hidden {
        hiddenCount += 1
      } else {
        posts[post.identity] = post
      }
    }
    guard !posts.isEmpty || hiddenCount > 0 else {
      Self.forYouLogger.error("For You got no posts back from /api/info")
      return nil
    }
    visibility?.tally.add(hiddenCount)
    let children = page.postIDs.compactMap { ThingID(fullname: $0).flatMap { posts[$0] } }.map { ListingChild<Either<PostData, CommentData>>(kind: "t3", data: .first($0)) }
    return (children, page.nextCursor)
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

extension AFError {
  var logKind: String {
    switch self {
    case .sessionTaskFailed: "network"
    case .responseSerializationFailed: "decode"
    case .responseValidationFailed: "status"
    case .explicitlyCancelled: "cancelled"
    default: "other"
    }
  }
}
