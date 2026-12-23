import Alamofire
import Foundation

extension RedditAPI {
  func fetchSub(_ name: String, account: RedditCredential) async -> ListingChild<SubredditData>? {
    switch await self.doRequest("\(RedditAPI.redditApiURLBase)\(name.hasPrefix("/r/") ? name : "/r/\(name)/")about.json?raw_json=1", method: .get, decodable: ListingChild<SubredditData>.self, account: account) {
    case let .success(data):
      return data
    case let .failure(error):
      print(error)
      return nil
    }
  }
}
