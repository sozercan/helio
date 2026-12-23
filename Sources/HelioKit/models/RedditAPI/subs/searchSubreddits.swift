import Foundation

extension RedditAPI {
  func searchSubreddits(_ query: String, after: String? = nil, limit: Int = 25, account: RedditCredential) async -> PageResult<SubredditData> {
    await fetchPage("\(RedditAPI.redditApiURLBase)/subreddits/search.json", params: SearchListingPayload(q: query, after: after, limit: limit), account: account, webSessionAuth: .cookie())
  }
}
