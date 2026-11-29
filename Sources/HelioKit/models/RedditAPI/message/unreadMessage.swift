import Alamofire
import Foundation

extension RedditAPI {
  func unreadMessage(_ fullname: String, altCredential: RedditCredential? = nil) async -> Bool? {
    let params = UnreadMessagePayload(id: fullname)
    switch await self.doRequest("\(RedditAPI.redditApiURLBase)/api/unread_message?raw_json=1", method: .post, params: params, altCredential: altCredential) {
    case .success:
      return true
    case .failure:
      return nil
    }
  }

  struct UnreadMessagePayload: Codable {
    var id: String
  }
}
