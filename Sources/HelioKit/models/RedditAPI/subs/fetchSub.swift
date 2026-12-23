import Alamofire
import Foundation

extension RedditAPI {
  func fetchSub(_ name: SubredditName) async -> ListingChild<SubredditData>? {
    switch await self.doRequest("\(RedditAPI.redditApiURLBase)/r/\(name)/about.json?raw_json=1", method: .get, decodable: ListingChild<SubredditData>.self) {
    case let .success(data):
      return data
    case let .failure(error):
      print(error)
      return nil
    }
  }
}
