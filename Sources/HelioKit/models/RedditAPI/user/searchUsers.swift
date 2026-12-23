import Foundation

extension RedditAPI {
  func searchUsers(_ query: String, after: String? = nil, limit: Int = 25, account: RedditCredential) async -> PageResult<UserData> {
    let result: PageResult<Either<UserData, BannedUser>> = await fetchPage("\(RedditAPI.redditApiURLBase)/users/search", params: SearchListingPayload(q: query, after: after, limit: limit), account: account)
    return result.map { page in
      page.compactMap { user in
        guard case let .first(user) = user else { return nil }
        return user
      }
    }
  }

  struct BannedUser: Codable, Hashable {
    let is_suspended: Bool?
    let is_blocked: Bool?
    let name: String?
  }
}
