import Defaults
import Foundation

typealias Multi = GenericRedditEntity<MultiData, AnyHashable>

extension Multi {
  convenience init(data: T) {
    self.init(identity: data.identity, data: data)
  }

  func fetchPosts(sort: SubListingSortOption = .best, after: String? = nil, surface: PostSurface, limit: Int = Defaults[.SubredditFeedDefSettings].chunkLoadSize, account: RedditCredential, visibility: PostVisibility = PostVisibility()) async -> PageResult<RedditEntityType> {
    guard let data else { return .failure(.unreadable) }
    return await RedditAPI.shared.fetchMultiPosts(path: data.path, sort: sort, after: after, limit: limit, account: account).map { page in
      page.compactMap { visibility.hides($0) ? nil : $0 }
        .mapItems { Post.initMultiple(datas: $0, account: account.authorizationID, surface: surface).map { .post($0) } }
    }
  }
}

struct MultiData: GenericRedditEntityDataType, Defaults.Serializable, Sendable {
  var can_edit: Bool?
  let display_name, name: String
  var icon_url: String?
  var subreddits: [MultiSub]?
  var over_18: Bool?
  let path: String
  var key_color: String?
  var id: String {
    path
  }

  var identity: MultiPath {
    MultiPath(path)
  }

  init(entity: CachedMulti) {
    self.display_name = entity.display_name ?? ""
    self.name = entity.name ?? ""
    self.icon_url = entity.icon_url
    self.subreddits = entity.subsArray.map { x in
      let data = SubredditData(entity: x)
      return MultiSub(name: data.display_name ?? "", data: data)
    }
    self.over_18 = entity.over_18
    self.path = entity.path ?? ""
    self.key_color = entity.key_color
  }
}

struct MultiSub: Codable, Hashable, Identifiable, Sendable {
  let name: String
  var id: String {
    name
  }

  var data: SubredditData?
}
