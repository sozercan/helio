import Alamofire
import Defaults
import Foundation

extension RedditAPI {
  func searchInSubreddit(_ feed: Feed, _ advanced: AdvancedPostsSearch, altCredential: RedditCredential? = nil) async -> ([ListingChild<Either<PostData, CommentData>>]?, String?)? {
    guard let path = feed.path(userName: nil) else { return nil }
    switch await self.doRequest(
      "\(RedditAPI.redditApiURLBase)\(path)search.json",
      method: .get,
      params: advanced,
      paramsLocation: .queryString,
      decodable: Listing<Either<PostData, CommentData>>.self,
      altCredential: altCredential,
      webSessionAuth: .cookie(),
    ) {
    case let .success(data):
      return (data.data?.children, data.data?.after)
    case .failure:
      return nil
    }
  }

  struct AdvancedPostsSearch: Encodable {
    var searchQuery: String
    var restrictSr: String
    var sort: String
    var time: String
    var limit: String
    var after: String

    init(after: String? = nil, query: FeedQuery, restrictSr: String = "true", sort: SearchSort, limit: Int = Defaults[.SubredditFeedDefSettings].chunkLoadSize) {
      self.after = after ?? ""
      self.searchQuery = query.redditQuery
      self.restrictSr = restrictSr
      self.limit = "\(limit)"
      self.sort = sort.order.rawValue
      self.time = sort.timeRange?.rawValue ?? ""
    }

    enum CodingKeys: String, CodingKey {
      case after
      case searchQuery = "q"
      case restrictSr = "restrict_sr"
      case sort
      case time = "t"
      case limit
      case rawJSON = "raw_json"
    }

    func encode(to encoder: Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encode(searchQuery, forKey: .searchQuery)
      try container.encode(after, forKey: .after)
      try container.encode(restrictSr, forKey: .restrictSr)
      try container.encode(sort, forKey: .sort)
      try container.encode(time, forKey: .time)
      try container.encode(limit, forKey: .limit)
      try container.encode(1, forKey: .rawJSON)
    }
  }
}
