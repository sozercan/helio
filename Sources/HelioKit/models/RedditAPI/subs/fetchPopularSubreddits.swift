import Alamofire
import Foundation
import os

extension RedditAPI {
  private static let discoverLogger = Logger(subsystem: "com.sertacozercan.helio", category: "Discover")

  func fetchPopularSubreddits(after: String? = nil, limit: Int = 25, altCredential: RedditCredential? = nil) async -> ([SubredditData], String?)? {
    let params = FetchPopularSubredditsPayload(limit: limit, after: after)
    switch await doRequest("\(RedditAPI.redditApiURLBase)/subreddits/popular.json", method: .get, params: params, paramsLocation: .queryString, decodable: Listing<SubredditData>.self, altCredential: altCredential, webSessionAuth: .cookie()) {
    case let .success(listing):
      return (listing.data?.children?.compactMap(\.data) ?? [], listing.data?.after)
    case let .failure(error):
      Self.discoverLogger.error("Popular subreddits failed: status \(error.responseCode ?? -1, privacy: .public) \(error.logKind, privacy: .public)")
      return nil
    }
  }

  struct FetchPopularSubredditsPayload: Codable {
    var limit: Int
    var after: String?
    var raw_json = 1
  }
}
