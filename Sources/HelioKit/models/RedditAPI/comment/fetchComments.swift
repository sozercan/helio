import Alamofire
import Foundation

extension RedditAPI {
  func fetchPost(subreddit: String?, postID: String, commentID: ThingID? = nil, sort: CommentSortOption = .confidence, altCredential: RedditCredential? = nil) async -> FetchPostCommentsResponse? {
    let params = FetchPostCommentsPayload(sort: sort.rawVal.value, limit: 100, depth: 15)
    let specificComment = commentID.map { "/comment/\($0.bareID)" } ?? ""
    switch await self.doRequest(
      "\(RedditAPI.redditApiURLBase)/r/\(subreddit ?? "all")/comments/\(postID)\(specificComment).json",
      method: .get,
      params: params,
      paramsLocation: .queryString,
      decodable: FetchPostCommentsResponse.self,
      altCredential: altCredential,
      webSessionAuth: .cookie(host: "www.reddit.com"),
    ) {
    case let .success(data):
      return data
    case let .failure(error):
      print(error)
      return nil
    }
  }

  struct FetchPostCommentsResponse: Decodable {
    let post: Listing<PostData>?
    let comments: Listing<CommentData>?

    init(from decoder: Decoder) throws {
      var container = try decoder.unkeyedContainer()
      post = container.isAtEnd ? nil : try container.decode(Listing<PostData>?.self)
      comments = container.isAtEnd ? nil : try container.decode(Listing<CommentData>?.self)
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
