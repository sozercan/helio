import Alamofire
import Foundation

extension RedditAPI {
  func vote(_ action: VoteAction, id: String, account: RedditCredential) async -> Bool {
    let params = VotePayload(dir: action.rawValue, id: id)
    switch await self.doRequest("\(RedditAPI.redditApiURLBase)/api/vote?raw_json=1", method: .post, params: params, account: account) {
    case .success:
      return true
    case .failure:
      return false
    }
  }

  struct VotePayload: Codable {
    let dir: String
    let id: String
    var api_type = "json"
  }

  enum VoteAction: String, Codable {
    case up = "1"
    case none = "0"
    case down = "-1"

    func boolVersion() -> Bool? {
      switch self {
      case .up:
        true
      case .none:
        nil
      case .down:
        false
      }
    }
  }
}
