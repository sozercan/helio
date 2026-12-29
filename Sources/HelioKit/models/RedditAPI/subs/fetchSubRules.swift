import Alamofire
import Foundation

extension RedditAPI {
  func fetchSubRules(_ name: SubredditName, account: RedditCredential) async -> FetchSubRulesResponse? {
    switch await self.doRequest("\(RedditAPI.redditApiURLBase)/r/\(name)/about/rules.json?raw_json=1", method: .get, decodable: FetchSubRulesResponse.self, account: account) {
    case let .success(data):
      return data
    case let .failure(error):
      print(error)
      return nil
    }
  }

  struct FetchSubRulesRule: Codable {
    let kind: String?
    let description: String?
    let short_name: String?
    let violation_reason: String?
  }

  struct FetchSubRulesResponse: Codable {
    let rules: [FetchSubRulesRule]?
    let site_rules: [String]?
  }
}
