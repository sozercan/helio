import Defaults
import Foundation

extension RedditAPI {
  func fetchMultiPosts(path: String, sort: SubListingSortOption = .best, after: String? = nil, limit: Int = Defaults[.SubredditFeedDefSettings].chunkLoadSize, account: RedditCredential) async -> PageResult<PostData> {
    let params = FetchSubsPayload(limit: limit, after: after)
    let base = path.hasSuffix("/") ? String(path.dropLast()) : path
    let endpoint = sort == .best ? "\(base).json" : "\(base)/\(Self.listingEndpoint(sort))"
    return await fetchPage("\(RedditAPI.redditApiURLBase)\(endpoint)", params: params, account: account)
  }
}
