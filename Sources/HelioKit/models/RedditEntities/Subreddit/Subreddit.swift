import CoreData
import Defaults
import Foundation
import SwiftData
import SwiftUI
import Synchronization

typealias Subreddit = GenericRedditEntity<SubredditData, AnyHashable>

extension Subreddit {
  static var prefix = "t5"
  var selfPrefix: String {
    Self.prefix
  }

  convenience init(data: T) {
    self.init(data: data, typePrefix: "\(Subreddit.prefix)_")
  }

  convenience init(id: String) {
    self.init(id: id, typePrefix: "\(Subreddit.prefix)_")
  }

  var isFeed: Bool {
    feedsAndSuch.contains(self.id)
  }

  var rawSubredditName: String {
    if let displayName = data?.display_name, !displayName.isEmpty {
      return displayName
    }
    var name = id
    if name.hasPrefix("/r/") {
      name = String(name.dropFirst(3))
    }
    if name.hasSuffix("/") {
      name = String(name.dropLast())
    }
    return name
  }

  @MainActor
  func localFavoriteToggle() -> Bool {
    UserCollectionsStore.shared.toggleLocalFavorite(self)
  }

  @MainActor
  func favoriteToggle(entity: CachedSub? = nil, account: RedditCredential?) {
    guard let entity, let name = data?.display_name,
          let account,
          let context = entity.managedObjectContext
    else { return }
    let snapshot = context.performAndWait {
      (credentialID: entity.helioCredentialID, fullname: entity.uuid, favorited: entity.user_has_favorited)
    }
    guard snapshot.credentialID == account.id, let fullname = snapshot.fullname,
          let persistence = AccountListPersistence(account: account)
    else { return }
    let previous = snapshot.favorited
    let requested = !previous
    guard let ticket = persistence.beginMutation(fullname: fullname) else { return }
    Task(priority: .userInitiated) {
      defer { persistence.finish(ticket) }
      guard await persistence.setFavorite(requested, fullname: fullname, expecting: previous), persistence.isCurrent(ticket) else { return }
      withAnimation { self.data?.user_has_favorited = requested }
      let result = await RedditAPI.shared.doRequest(
        "\(RedditAPI.redditApiURLBase)/api/favorite", method: .post,
        params: RedditAPI.FavoritePayload(make_favorite: requested, sr_name: name),
        paramsLocation: .queryString, account: persistence.credential,
      )
      if case .failure = result,
         persistence.isCurrent(ticket),
         await persistence.setFavorite(previous, fullname: fullname, expecting: requested),
         self.data?.user_has_favorited == requested
      {
        withAnimation {
          self.data?.user_has_favorited = previous
        }
      }
    }
  }

  @MainActor
  func subscribeToggle(optimistic: Bool = false, account: RedditCredential?, _ cb: (() -> Void)? = nil) {
    guard let data, let account,
          let persistence = AccountListPersistence(account: account),
          let ticket = persistence.beginMutation(fullname: data.name)
    else { cb?()
      return
    }
    Task(priority: .userInitiated) {
      defer { persistence.finish(ticket)
        cb?()
      }
      guard let previous = await persistence.isSubscribed(fullname: data.name), persistence.isCurrent(ticket) else { return }
      let requested = !previous
      var rollback: AccountListPersistence.SubscriptionRollback?
      if optimistic {
        guard let change = await persistence.optimisticallySetSubscription(requested, subreddit: data, expecting: previous), persistence.isCurrent(ticket) else { return }
        rollback = change
        withAnimation { self.data?.user_is_subscriber = requested }
      }
      guard persistence.isCurrent(ticket) else { return }
      let result = await RedditAPI.shared.doRequest(
        "\(RedditAPI.redditApiURLBase)/api/subscribe", method: .post,
        params: RedditAPI.SubscribePayload(action: requested ? .sub : .unsub, sr: data.name),
        paramsLocation: .queryString, account: persistence.credential,
      )
      guard persistence.isCurrent(ticket) else { return }
      let state: Bool
      let saved: Bool
      switch result {
      case .success:
        state = requested
        saved = await persistence.setSubscription(requested, subreddit: data)
      case .failure:
        guard let rollback else { return }
        state = previous
        saved = await persistence.rollbackSubscription(rollback)
      }
      guard saved, persistence.isCurrent(ticket) else { return }
      withAnimation {
        self.data?.user_is_subscriber = state
        if case .failure = result, let rollback {
          self.data?.user_has_favorited = rollback.previousFavorite
        }
      }
    }
  }

  func refreshSubreddit(account: RedditCredential?) async {
    if let account, let data = await (RedditAPI.shared.fetchSub(data?.display_name ?? id, account: account))?.data, id != savedKeyword {
      await MainActor.run {
        withAnimation {
          self.data = data
        }
      }
    }
  }

  func loadIfNeeded(account: RedditCredential?) async {
    guard let account, data == nil, !feedsAndSuch.contains(id) else { return }
    if let data = await RedditInfoLoader.shared.subreddit(named: rawSubredditName, account: account) {
      await MainActor.run {
        self.data = data
      }
    }
  }

  private static let flairsFetched = Mutex<Set<String>>([])

  static func fetchAndCacheFlairsFrom(_ subID: String, account: RedditCredential) async {
    let key = subID.lowercased()
    guard flairsFetched.withLock({ $0.insert(key).inserted }) else { return }
    guard let flairs = await RedditAPI.shared.getFlairs(subID, account: account) else {
      flairsFetched.withLock { _ = $0.remove(key) }
      return
    }
    let context = PersistenceController.shared.container.viewContext
    await context.perform {
      let fetchRequest = NSFetchRequest<CachedFilter>(entityName: "CachedFilter")
      fetchRequest.predicate = NSPredicate(format: "subID == %@", subID)
      let existentFlairs = (try? context.fetch(fetchRequest)) ?? []
      for flair in flairs {
        if let foundFlair = existentFlairs.first(where: { $0.text == flair.text }) {
          foundFlair.update(flair)
        } else {
          _ = CachedFilter(context: context, subID: subID, flair)
        }
      }
      try? context.save()
    }
  }

  func fetchAndCacheFlairs(account: RedditCredential?) async {
    guard let account, !isFeed else { return }
    await Self.fetchAndCacheFlairsFrom(rawSubredditName, account: account)
  }

  func fetchRules(account: RedditCredential?) async -> RedditAPI.FetchSubRulesResponse? {
    if let account, let data = await RedditAPI.shared.fetchSubRules(data?.display_name ?? id, account: account) {
      return data
    }
    return nil
  }

  static func discoverEntities(_ subs: [SubredditData]) -> [RedditEntityType] {
    subs.filter { $0.user_is_subscriber != true && $0.display_name?.lowercased() != "home" }
      .map { .subreddit(Subreddit(data: $0)) }
  }

  func cacheFlairsFromPosts(_ entities: [RedditEntityType]) async {
    var flairs: [String: (textColor: String?, bgColor: String?)] = [:]
    for entity in entities {
      if case let .post(post) = entity, let postData = post.data, let flairText = postData.link_flair_text, flairs[flairText] == nil {
        flairs[flairText] = (postData.link_flair_text_color, postData.link_flair_background_color)
      }
    }
    guard !flairs.isEmpty else { return }
    let subID = rawSubredditName
    let context = PersistenceController.shared.container.newBackgroundContext()
    await context.perform {
      let fetchRequest = CachedFilter.fetchRequest()
      fetchRequest.predicate = NSPredicate(format: "subID == %@", subID)
      let existing = Set(((try? context.fetch(fetchRequest)) ?? []).compactMap(\.text))
      let new = flairs.filter { !existing.contains($0.key) }
      guard !new.isEmpty else { return }
      for (text, colors) in new {
        let newFilter = CachedFilter(context: context)
        newFilter.subID = subID
        newFilter.type = .modFlair
        newFilter.text = text
        newFilter.textColor = colors.textColor
        newFilter.bgColor = colors.bgColor
      }
      try? context.save()
    }
  }

  func fetchPosts(sort: SubListingSortOption = .best, after: String? = nil, searchText: String? = nil, contentWidth: CGFloat = .screenW, flair: String? = nil, limit: Int = Defaults[.SubredditFeedDefSettings].chunkLoadSize, account: RedditCredential, visibility: PostVisibility = PostVisibility()) async -> PageResult<RedditEntityType> {
    if id == discoverKeyword {
      return await RedditAPI.shared.fetchPopularSubreddits(after: after, limit: limit, account: account).map { page in
        page.compactMap { Self.discoverEntities([$0]).first }
      }
    }
    let showAll = Defaults[.SubredditFeedDefSettings].showHiddenEnabled(for: settingsLookupKeys)
    let result = if id == forYouKeyword {
      await RedditAPI.shared.fetchForYouPosts(after: after, account: account)
    } else if flair == nil, searchText == nil {
      await RedditAPI.shared.fetchSubPosts(data?.url ?? (id == "home" ? "" : id), limit: limit, sort: sort, after: after, showAll: showAll, account: account)
    } else {
      await RedditAPI.shared.searchInSubreddit(data?.url ?? (id == "home" ? nil : id), RedditAPI.AdvancedPostsSearch(after: after, subreddit: data?.url ?? (id == "home" ? "" : id), flairs: flair == nil ? nil : [flair!], searchQuery: searchText, sortOption: sort, limit: limit), account: account)
    }
    let entities: PageResult<RedditEntityType> = result.map { page in
      let visible = page.compactMap { item -> Either<PostData, CommentData>? in
        if case let .first(post) = item, visibility.hides(post) {
          return nil
        }
        return item
      }
      return visible.mapItems { items -> [RedditEntityType] in
        let posts = items.compactMap { item -> PostData? in
          if case let .first(post) = item {
            return post
          }
          return nil
        }
        guard posts.count < items.count else {
          return Post.initMultiple(datas: posts, sub: self, contentWidth: contentWidth).map { .post($0) }
        }
        return items.map { item -> RedditEntityType in
          switch item {
          case let .first(post): .post(Post(data: post, contentWidth: contentWidth))
          case let .second(comment): .comment(Comment(data: comment))
          }
        }
      }
    }
    if case let .success(page) = entities {
      Task(priority: .utility) { await cacheFlairsFromPosts(page.items) }
    }
    return entities
  }
}

struct SubListingSort: Codable, Identifiable {
  var icon: String
  var value: String
  var id: String {
    value
  }
}

enum SubListingSortOption: Codable, Hashable, Defaults.Serializable {
  case best, hot, new, rising, controversial(TopListingSortOption), top(TopListingSortOption)

  static let simple: [Self] = [.best, .hot, .new, .rising]
  static let ranged: [(parent: Self, option: (TopListingSortOption) -> Self)] = [
    (.controversial(.day), Self.controversial),
    (.top(.all), Self.top),
  ]

  var meta: (label: String, icon: String) {
    switch self {
    case .best: ("Best", "trophy")
    case .hot: ("Hot", "flame")
    case .new: ("New", "newspaper")
    case .rising: ("Rising", "chart.line.uptrend.xyaxis")
    case .controversial: ("Controversial", "figure.fencing")
    case let .top(range): ("Top", range.icon)
    }
  }

  var timeRange: TopListingSortOption? {
    switch self {
    case let .top(range), let .controversial(range): range
    case .best, .hot, .new, .rising: nil
    }
  }

  var searchSort: String {
    switch self {
    case .best, .controversial: "relevance"
    case .hot, .rising: "hot"
    case .new: "new"
    case .top: "top"
    }
  }

  enum TopListingSortOption: String, Codable, CaseIterable {
    case hour, day, week, month, year, all

    var icon: String {
      switch self {
      case .hour: "clock"
      case .day: "sun.max"
      case .week: "clock.arrow.2.circlepath"
      case .month: "calendar"
      case .year: "globe.americas.fill"
      case .all: "arrow.up.circle.badge.clock"
      }
    }
  }

  private enum CodingKeys: String, CodingKey {
    case best, hot, new, rising, controversial, top
  }

  private enum RangeKeys: String, CodingKey {
    case range = "_0"
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    guard let key = container.allKeys.first else {
      throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "No sort option"))
    }
    switch key {
    case .best: self = .best
    case .hot: self = .hot
    case .new: self = .new
    case .rising: self = .rising
    case .controversial:
      let nested = try container.nestedContainer(keyedBy: RangeKeys.self, forKey: .controversial)
      self = try .controversial(nested.decodeIfPresent(TopListingSortOption.self, forKey: .range) ?? .day)
    case .top:
      let nested = try container.nestedContainer(keyedBy: RangeKeys.self, forKey: .top)
      self = try .top(nested.decode(TopListingSortOption.self, forKey: .range))
    }
  }
}

extension Subreddit {
  var settingsKey: String {
    Self.settingsKey(fullname: data?.name, bareID: data?.id, name: data?.display_name, id: id, saved: CachedDefaults[.SubredditFeedDefSettings].compactPerSubreddit)
  }

  var settingsLookupKeys: [String] {
    [settingsKey, data?.name, data?.id, data?.display_name, id]
      .compactMap(\.self)
      .filter { !$0.isEmpty }
  }

  var supportsShowAllParameter: Bool {
    RedditAPI.supportsShowAll(subredditPath: data?.url ?? (id == "home" ? "" : id))
  }

  static func settingsKey(fullname: String?, bareID: String?, name: String?, id: String, saved: [String: Bool]) -> String {
    let fullname = fullname.flatMap { $0.isEmpty ? nil : $0 }
    let keys = [fullname, bareID, name, name?.lowercased(), id].compactMap(\.self)
    return keys.first { saved[$0] != nil } ?? fullname ?? id
  }
}
