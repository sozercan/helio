import Alamofire
import Foundation

extension RedditAPI {
  func fetchPost(subreddit: String?, postID: String, commentID: ThingID? = nil, sort: CommentSortOption = .confidence, account: RedditCredential) async -> Result<FetchPostCommentsResponse, RequestFailure> {
    let params = FetchPostCommentsPayload(sort: sort.rawVal.value, limit: 100, depth: 15)
    let specificComment = commentID.map { "/comment/\($0.bareID)" } ?? ""
    return await doRequest(
      "\(RedditAPI.redditApiURLBase)/r/\(subreddit ?? "all")/comments/\(postID)\(specificComment).json",
      method: .get,
      params: params,
      paramsLocation: .queryString,
      decodable: FetchPostCommentsResponse.self,
      account: account,
      webSessionAuth: .cookie(host: "www.reddit.com"),
    )
  }

  struct FetchPostCommentsResponse: Decodable {
    let post: Listing<PostData>?
    let comments: Listing<CommentItem>?

    init(from decoder: Decoder) throws {
      var container = try decoder.unkeyedContainer()
      post = container.isAtEnd ? nil : try container.decode(Listing<PostData>?.self)
      comments = container.isAtEnd ? nil : try container.decode(Listing<CommentItem>?.self)
    }
  }

  struct FetchPostCommentsPayload: Codable {
    var sort: String
    var limit: Int
    var depth: Int
    var comment: String?
    var raw_json = 1
  }
}
