import Defaults
import Foundation
import SwiftUI

typealias User = GenericRedditEntity<UserData, AnyHashable>

extension User {
  convenience init(data: T) {
    self.init(identity: data.identity, data: data)
  }

  convenience init(name: String) {
    self.init(identity: Username(name))
  }

  var name: String {
    data?.name ?? identity.name
  }

  func refetchOverview(
    section: UserListingSection = .overview,
    _ after: String? = nil,
    surface: PostSurface,
    limit: Int = Defaults[.SubredditFeedDefSettings].chunkLoadSize,
    account: RedditCredential,
  ) async -> PageResult<RedditEntityType> {
    let result = await RedditAPI.shared.fetchUserOverview(name, section: section, after, limit: limit, account: account)
    return result.map { page in
      page.mapItems { RedditEntityType.rows($0, account: account.authorizationID, surface: surface) }
    }
  }

  func setFriend(_ isFriend: Bool, account: RedditCredential) async -> Bool {
    await RedditAPI.shared.setFriend(name, isFriend: isFriend, account: account)
  }

  func fetchItself() {
    Task(priority: .background) {
      if let account = await ScreenAccount.selected?.credential, let data = await RedditAPI.shared.fetchUser(name, account: account) {
        await MainActor.run { withAnimation {
          self.data = data
        } }
      }
    }
  }
}

struct UserData: GenericRedditEntityDataType {
  var id: String
  let icon_img: String?
  var is_suspended: Bool?
  var suspension_expiration_utc: Double?
  var is_friend: Bool?
  var link_karma: Int?
  var total_karma: Int?
  var comment_karma: Int?
  var created: Double?
  var snoovatar_img: String?
  var name: String
  var inbox_count: Int?
  var is_mod: Bool?
  let subreddit: UserDataSubreddit?

  var identity: Username {
    Username(name)
  }
}

struct UserDataSubreddit: Codable, Hashable {
  let banner_img: String?
  let icon_img: String?
  let public_description: RedditMarkdown?
}
