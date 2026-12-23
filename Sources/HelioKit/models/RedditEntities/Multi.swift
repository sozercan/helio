import Defaults
import Foundation
import UIKit

typealias Multi = GenericRedditEntity<MultiData, AnyHashable>

extension Multi {
  convenience init(data: T) {
    self.init(identity: data.identity, data: data)
  }

  func fetchPosts(sort: SubListingSortOption = .best, after: String? = nil, contentWidth: CGFloat = .screenW, limit: Int = Defaults[.SubredditFeedDefSettings].chunkLoadSize, account: RedditCredential, visibility: PostVisibility = PostVisibility()) async -> PageResult<RedditEntityType> {
    guard let data else { return .failure(.unreadable) }
    return await RedditAPI.shared.fetchMultiPosts(path: data.path, sort: sort, after: after, limit: limit, account: account).map { page in
      page.compactMap { visibility.hides($0) ? nil : $0 }
        .mapItems { Post.initMultiple(datas: $0, account: account.authorizationID, contentWidth: contentWidth).map { .post($0) } }
    }
  }
}

struct MultiData: GenericRedditEntityDataType, Defaults.Serializable, Sendable {
  var can_edit: Bool?
  let display_name, name: String
  var description_html: String?
  var num_subscribers: Int?
  var copied_from: String?
  var icon_url: String?
  var subreddits: [MultiSub]?
  var created_utc: Double?
  var created: Double?
  let visibility: MultiVisibility?
  var over_18: Bool?
  let path: String
  var key_color: String?
  var owner: String?
  var is_subscriber: Bool?
  var is_favorited: Bool?
  var description_md: String?
  var owner_id: String?
  var id: String {
    path
  }

  var identity: MultiPath {
    MultiPath(path)
  }

  init(entity: CachedMulti) {
    self.display_name = entity.display_name ?? ""
    self.name = entity.name ?? ""
    self.description_html = nil
    self.num_subscribers = nil
    self.copied_from = nil
    self.icon_url = entity.icon_url
    self.subreddits = entity.subsArray.map { x in
      let data = SubredditData(entity: x)
      return MultiSub(name: data.display_name ?? "", data: data)
    }
    self.created_utc = nil
    self.visibility = nil
    self.over_18 = entity.over_18
    self.path = entity.path ?? ""
    self.owner = nil
    self.key_color = entity.key_color
    self.is_subscriber = nil
    self.is_favorited = nil
    self.owner_id = nil
    self.description_md = nil
  }
}

struct MultiSub: Codable, Hashable, Identifiable, Sendable {
  let name: String
  var id: String {
    name
  }

  var data: SubredditData?
}

enum MultiVisibility: String, CaseIterable, Codable, Sendable {
  case priv = "private"
  case pub = "public"
  case hid = "hidden"
}
