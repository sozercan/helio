import Alamofire
import Foundation

extension RedditAPI {
  struct UserSearchPage {
    let users: [UserData]
    let after: String?
    let unavailable: Int
  }

  func searchUsers(_ query: String, after: String? = nil, limit: Int = 25, altCredential: RedditCredential? = nil) async -> UserSearchPage? {
    let params = SearchListingPayload(q: query, after: after, limit: limit)
    switch await self.doRequest("\(RedditAPI.redditApiURLBase)/users/search", method: .get, params: params, paramsLocation: .queryString, decodable: Listing<Either<UserData, BannedUser>>.self, altCredential: altCredential) {
    case let .success(data):
      guard let listing = data.data, let children = listing.children else { return nil }
      let users = children.compactMap { child -> UserData? in
        guard case let .first(user) = child.data else { return nil }
        return user
      }
      return UserSearchPage(users: users, after: listing.after, unavailable: children.count - users.count)
    case .failure:
      return nil
    }
  }

  struct BannedUser: Codable, Hashable {
    let is_suspended: Bool?
    let is_blocked: Bool?
    let name: String?
  }
}
