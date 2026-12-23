import Foundation

extension RedditAPI {
  func fetchPopularSubreddits(after: String? = nil, limit: Int = 25, account: RedditCredential) async -> PageResult<SubredditData> {
    await fetchPage("\(RedditAPI.redditApiURLBase)/subreddits/popular.json", params: FetchPopularSubredditsPayload(limit: limit, after: after), account: account, webSessionAuth: .cookie())
  }

  struct FetchPopularSubredditsPayload: Codable {
    var limit: Int
    var after: String?
    var raw_json = 1
  }
}
