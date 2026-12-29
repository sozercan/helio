import Alamofire
import Foundation

extension RedditAPI {
  func getFlairs(_ subName: String, account: RedditCredential) async -> [Flair]? {
    switch await self.doRequest("\(RedditAPI.redditApiURLBase)/r/\(subName)/api/link_flair_v2?raw_json=1", method: .get, decodable: [Flair].self, account: account) {
    case let .success(data):
      data
    case .failure:
      nil
    }
  }
}

struct Flair: Codable, Hashable, Identifiable, Sendable {
  let text: String
  let text_color: String?
  let mod_only: Bool?
  let background_color: String?
  let id: String
}
