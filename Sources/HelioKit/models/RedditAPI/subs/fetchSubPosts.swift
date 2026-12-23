import Alamofire
import Defaults
import Foundation

extension RedditAPI {
  static func resolvedShowParameter(feed: Feed, showAll: Bool, isWebSession: Bool) -> String? {
    showAll && !isWebSession && feed.community != nil ? "all" : nil
  }

  func fetchSubPosts(_ feed: Feed, limit: Int = Defaults[.SubredditFeedDefSettings].chunkLoadSize, sort: SubListingSortOption = .best, after: String? = nil, showAll: Bool = false, account: RedditCredential) async -> PageResult<Either<PostData, CommentData>> {
    guard let path = feed.path(userName: account.userName) else { return .failure(.notSignedIn) }
    let showParam = Self.resolvedShowParameter(feed: feed, showAll: showAll, isWebSession: account.isWebSession)
    let params = FetchSubPostsPayload(limit: limit, after: after, show: showParam)

    let urlString = "\(RedditAPI.redditApiURLBase)\(path)\(Self.listingEndpoint(sort))".replacingOccurrences(of: " ", with: "%20")

    return await fetchPage(urlString, params: params, account: account)
  }

  static func listingEndpoint(_ sort: SubListingSortOption) -> String {
    switch sort {
    case .best: "best.json"
    case .hot: "hot.json"
    case .new: "new.json"
    case .rising: "rising.json"
    case let .top(range): "top.json?t=\(range.rawValue)"
    case let .controversial(range): "controversial.json?t=\(range.rawValue)"
    }
  }

  struct FetchSubPostsPayload: Codable {
    var limit: Int
    var after: String?
    var count: Int
    var f: String?
    var show: String?
    var raw_json: Int

    init(limit: Int, after: String? = nil, count: Int = 0, flair: String? = nil, show: String? = nil, raw_json: Int = 1) {
      self.limit = limit
      self.after = after
      self.count = count
      if let flair {
        self.f = "flair_name:\"\(flair)\""
      }
      self.show = show
      self.raw_json = raw_json
    }
  }
}
