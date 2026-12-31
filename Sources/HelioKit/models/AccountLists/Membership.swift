import CoreData
import SwiftUI

struct Membership: Hashable, Sendable {
  var subscribed = false
  var favorite = false
}

extension CachedSub {
  var membership: Membership {
    Membership(subscribed: user_is_subscriber, favorite: user_is_subscriber && user_has_favorited)
  }

  @MainActor static func rows(fullname: String?) -> FetchRequest<CachedSub> {
    FetchRequest(sortDescriptors: [], predicate: fullname.map { NSPredicate(format: "uuid == %@", $0) } ?? NSPredicate(value: false), animation: .default)
  }

  static func joinedCommunities(credentialID: UUID, favoritesOnly: Bool = false) -> NSPredicate {
    NSCompoundPredicate(andPredicateWithSubpredicates: [
      NSPredicate(format: "helioCredentialID == %@ AND user_is_subscriber == YES", credentialID as CVarArg),
      NSPredicate(format: "display_name == nil OR NOT display_name BEGINSWITH[c] %@", SubredditName.profilePrefix),
    ] + (favoritesOnly ? [NSPredicate(format: "user_has_favorited == YES")] : []))
  }
}

extension Sequence<CachedSub> {
  func membership(fullname: String?, credentialID: UUID?) -> Membership {
    let rows = filter { $0.uuid == fullname && $0.helioCredentialID == credentialID }.map(\.membership)
    return Membership(subscribed: rows.contains(where: \.subscribed), favorite: rows.contains(where: \.favorite))
  }
}

extension AccountListPersistence {
  func toggleFavorite(_ subreddit: Subreddit, collections: UserCollectionsStore = .shared, send: (_ favorite: Bool, _ name: String) async -> Bool) async {
    guard let data = subreddit.data, let name = data.display_name, let ticket = beginMutation(fullname: data.name) else { return }
    defer { finish(ticket) }
    guard let membership = await membership(fullname: data.name), isCurrent(ticket) else { return }
    let isLocal = collections.isLocallyFavorited(subreddit)
    if isLocal || !membership.subscribed {
      collections.toggleLocalFavorite(subreddit)
    }
    guard membership.subscribed, membership.favorite || !isLocal else { return }
    let requested = !membership.favorite
    guard await setFavorite(requested, fullname: data.name, expecting: !requested), isCurrent(ticket) else { return }
    subreddit.data?.user_has_favorited = requested
    if await !send(requested, name), isCurrent(ticket), await setFavorite(!requested, fullname: data.name, expecting: requested) {
      subreddit.data?.user_has_favorited = !requested
    }
  }
}

struct FavoriteSubreddit: Identifiable {
  let name: SubredditName
  let subreddit: () -> Subreddit
  let membership: Membership

  var id: SubredditName {
    name
  }

  static func list(joined: some Sequence<CachedSub>, local: [Subreddit]) -> [FavoriteSubreddit] {
    let local = Dictionary(local.compactMap { sub in sub.name.map { ($0, sub) } }, uniquingKeysWith: { $1 })
    var favorites: [SubredditName: FavoriteSubreddit] = [:]
    for (name, sub) in local {
      favorites[name] = FavoriteSubreddit(name: name, subreddit: { sub.data.map { Subreddit(data: $0) } ?? Subreddit(sub.feed) }, membership: Membership(favorite: true))
    }
    for cached in joined where cached.user_has_favorited || !local.isEmpty {
      guard let name = cached.display_name.flatMap({ SubredditName($0) }), cached.user_has_favorited || local[name] != nil else { continue }
      favorites[name] = FavoriteSubreddit(name: name, subreddit: { Subreddit(data: SubredditData(entity: cached)) }, membership: Membership(subscribed: true, favorite: true))
    }
    return favorites.values.sorted { $0.name.key < $1.name.key }
  }
}
