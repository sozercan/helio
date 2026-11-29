import Alamofire
import Foundation

extension RedditAPI {
  enum ModAction: Equatable {
    case approve
    case remove(spam: Bool)
    case lock(Bool)
    case sticky(Bool)
    case distinguish(Bool)
    case nsfw(Bool)
    case spoiler(Bool)

    var path: String {
      switch self {
      case .approve: "approve"
      case .remove: "remove"
      case let .lock(on): on ? "lock" : "unlock"
      case .sticky: "set_subreddit_sticky"
      case .distinguish: "distinguish"
      case let .nsfw(on): on ? "marknsfw" : "unmarknsfw"
      case let .spoiler(on): on ? "spoiler" : "unspoiler"
      }
    }

    func payload(_ fullname: String) -> [String: String] {
      var fields = ["id": fullname, "api_type": "json"]
      switch self {
      case let .remove(spam): fields["spam"] = spam ? "true" : "false"
      case let .sticky(on): fields["state"] = on ? "true" : "false"
      case let .distinguish(on): fields["how"] = on ? "yes" : "no"
      case .approve, .lock, .nsfw, .spoiler: break
      }
      return fields
    }
  }

  func moderate(_ action: ModAction, fullname: String, altCredential: RedditCredential? = nil) async -> ComposeResult {
    switch await doRequest("\(RedditAPI.redditApiURLBase)/api/\(action.path)", method: .post, params: action.payload(fullname), altCredential: altCredential) {
    case let .success(body):
      if let data = body.data(using: .utf8), let response = try? JSONDecoder().decode(RedditJSONResponse.self, from: data), let message = response.errorMessage {
        return .rejected(message)
      }
      return .sent
    case .failure:
      return .failed
    }
  }

  func fetchModQueue(after: String?, limit: Int, altCredential: RedditCredential? = nil) async -> ([Either<PostData, CommentData>]?, String?)? {
    let params = FetchSubPostsPayload(limit: limit, after: after)
    switch await doRequest("\(RedditAPI.redditApiURLBase)/r/mod/about/modqueue.json", method: .get, params: params, paramsLocation: .queryString, decodable: Listing<Either<PostData, CommentData>>.self, altCredential: altCredential) {
    case let .success(listing):
      return (listing.data?.children?.compactMap(\.data), listing.data?.after)
    case .failure:
      return nil
    }
  }
}
