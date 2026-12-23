import Alamofire
import Foundation

extension RedditAPI {
  func unreadMessage(_ fullname: String, account: RedditCredential) async -> Bool {
    let params = UnreadMessagePayload(id: fullname)
    switch await self.doRequest("\(RedditAPI.redditApiURLBase)/api/unread_message?raw_json=1", method: .post, params: params, account: account) {
    case .success:
      return true
    case .failure:
      return false
    }
  }

  struct UnreadMessagePayload: Codable {
    var id: String
  }
}
