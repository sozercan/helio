import Alamofire
import Foundation

extension RedditAPI {
  func searchSubreddits(_ query: String, after: String? = nil, limit: Int = 25, altCredential: RedditCredential? = nil) async -> (communities: [SubredditData], after: String?)? {
    let params = SearchListingPayload(q: query, after: after, limit: limit)
    switch await self.doRequest("\(RedditAPI.redditApiURLBase)/subreddits/search.json", method: .get, params: params, paramsLocation: .queryString, decodable: Listing<SubredditData>.self, altCredential: altCredential, webSessionAuth: .cookie()) {
    case let .success(data):
      guard let listing = data.data, let children = listing.children else { return nil }
      return (children.compactMap(\.data), listing.after)
    case .failure:
      return nil
    }
  }
}
