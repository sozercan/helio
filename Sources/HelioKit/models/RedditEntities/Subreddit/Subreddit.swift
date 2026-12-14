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
  func favoriteToggle(entity: CachedSub? = nil) {
    guard let entity, let name = data?.display_name,
          let credential = RedditCredentialsManager.shared.selectedCredential,
          let context = entity.managedObjectContext
    else { return }
    let snapshot = context.performAndWait {
      (credentialID: entity.helioCredentialID, fullname: entity.uuid, favorited: entity.user_has_favorited)
    }
    guard snapshot.credentialID == credential.id, let fullname = snapshot.fullname,
          let persistence = AccountListPersistence(account: credential)
    else { return }
    let previous = snapshot.favorited
    let requested = !previous
    guard let ticket = persistence.beginMutation(fullname: fullname) else { return }
    Task(priority: .userInitiated) {
      defer { persistence.finish(ticket) }
      guard await persistence.setFavorite(requested, fullname: fullname, expecting: previous), persistence.isCurrent(ticket) else { return }
      if RedditCredentialsManager.shared.selectedCredential?.authorizationID == credential.authorizationID {
        withAnimation { self.data?.user_has_favorited = requested }
      }
      let result = await RedditAPI.shared.doRequest(
        "\(RedditAPI.redditApiURLBase)/api/favorite", method: .post,
        params: RedditAPI.FavoritePayload(make_favorite: requested, sr_name: name),
        paramsLocation: .queryString, altCredential: persistence.credential,
      )
      if case .failure = result,
         persistence.isCurrent(ticket),
         await persistence.setFavorite(previous, fullname: fullname, expecting: requested),
         RedditCredentialsManager.shared.selectedCredential?.authorizationID == credential.authorizationID,
         self.data?.user_has_favorited == requested
      {
        withAnimation {
          self.data?.user_has_favorited = previous
        }
      }
    }
  }

  @MainActor
  func subscribeToggle(optimistic: Bool = false, expectedAuthorization: RedditCredential.AuthorizationID? = nil, _ cb: (() -> Void)? = nil) {
    guard let data, let credential = RedditCredentialsManager.shared.selectedCredential,
          let persistence = AccountListPersistence(account: credential), expectedAuthorization == nil || expectedAuthorization == credential.authorizationID,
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
        if RedditCredentialsManager.shared.selectedCredential?.authorizationID == credential.authorizationID {
          withAnimation { self.data?.user_is_subscriber = requested }
        }
      }
      guard persistence.isCurrent(ticket) else { return }
      let result = await RedditAPI.shared.doRequest(
        "\(RedditAPI.redditApiURLBase)/api/subscribe", method: .post,
        params: RedditAPI.SubscribePayload(action: requested ? .sub : .unsub, sr: data.name),
        paramsLocation: .queryString, altCredential: persistence.credential,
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
      guard saved, persistence.isCurrent(ticket),
            RedditCredentialsManager.shared.selectedCredential?.authorizationID == credential.authorizationID
      else { return }
      withAnimation {
        self.data?.user_is_subscriber = state
        if case .failure = result, let rollback {
          self.data?.user_has_favorited = rollback.previousFavorite
        }
      }
    }
  }

  func refreshSubreddit() async {
    if let data = await (RedditAPI.shared.fetchSub(data?.display_name ?? id))?.data, id != savedKeyword {
      await MainActor.run {
        withAnimation {
          self.data = data
        }
      }
    }
  }

  func loadIfNeeded() async {
    guard data == nil, !feedsAndSuch.contains(id) else { return }
    if let data = await RedditInfoLoader.shared.subreddit(named: rawSubredditName) {
      await MainActor.run {
        self.data = data
      }
    }
  }

  private static let flairsFetched = Mutex<Set<String>>([])

  static func fetchAndCacheFlairsFrom(_ subID: String) async {
    let key = subID.lowercased()
    guard flairsFetched.withLock({ $0.insert(key).inserted }) else { return }
    guard let flairs = await RedditAPI.shared.getFlairs(subID) else {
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

  func fetchAndCacheFlairs() async {
    guard !isFeed else { return }
    await Self.fetchAndCacheFlairsFrom(rawSubredditName)
  }

  func fetchRules() async -> RedditAPI.FetchSubRulesResponse? {
    if let data = await RedditAPI.shared.fetchSubRules(data?.display_name ?? id) {
      return data
    }
    return nil
  }

  static func discoverEntities(_ subs: [SubredditData], hideNSFW: Bool) -> [RedditEntityType] {
    subs.filter { sub in
      !(hideNSFW && sub.over18 == true) && sub.user_is_subscriber != true && sub.display_name?.lowercased() != "home"
    }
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

  func fetchPosts(sort: SubListingSortOption = .best, after: String? = nil, searchText: String? = nil, contentWidth: CGFloat = .screenW, flair: String? = nil, limit: Int = Defaults[.SubredditFeedDefSettings].chunkLoadSize, altCredential: RedditCredential? = nil, visibility: PostVisibility = PostVisibility()) async -> ([RedditEntityType]?, String?)? {
    if id == discoverKeyword {
      guard let (subs, next) = await RedditAPI.shared.fetchPopularSubreddits(after: after, limit: limit, altCredential: altCredential) else { return nil }
      let entities = Self.discoverEntities(subs, hideNSFW: CachedDefaults[.ContentFilterDefSettings].hideNSFW)
      visibility.tally.add(subs.count - entities.count)
      return (entities, next)
    }
    let showAll = Defaults[.SubredditFeedDefSettings].showHiddenEnabled(for: settingsLookupKeys)
    let response = if id == forYouKeyword {
      await RedditAPI.shared.fetchForYouPosts(after: after, altCredential: altCredential, visibility: visibility)
    } else if flair == nil, searchText == nil {
      await RedditAPI.shared.fetchSubPosts(data?.url ?? (id == "home" ? "" : id), limit: limit, sort: sort, after: after, showAll: showAll, altCredential: altCredential)
    } else {
      await RedditAPI.shared.searchInSubreddit(data?.url ?? (id == "home" ? nil : id), RedditAPI.AdvancedPostsSearch(after: after, subreddit: data?.url ?? (id == "home" ? "" : id), flairs: flair == nil ? nil : [flair!], searchQuery: searchText, sortOption: sort, limit: limit), altCredential: altCredential)
    }
    if let response, let data = response.0 {
      var isMixed = false
      let datas = data.compactMap {
        if case .second = $0.data {
          isMixed = true
        }
        return $0.data
      }
      var entities = [RedditEntityType]()
      if isMixed {
        let hidden = datas.filter {
          if case let .first(postData) = $0 {
            return visibility.hides(postData)
          }
          return false
        }.count
        visibility.tally.add(hidden)
        entities = datas.compactMap {
          switch $0 {
          case let .first(postData):
            visibility.hides(postData) ? nil : .post(.init(data: postData, contentWidth: contentWidth))
          case let .second(commentData):
            .comment(.init(data: commentData))
          }
        }
      } else {
        entities = Post.initMultiple(datas: visibility.visible(data.compactMap {
          if case let .first(postData) = $0.data {
            return postData
          }
          return nil
        }), sub: self, contentWidth: contentWidth).map { .post($0) }
      }

      Task(priority: .utility) { [entities] in await cacheFlairsFromPosts(entities) }
      return (entities, response.1)
    }
    return nil
  }
}

struct SubListingSort: Codable, Identifiable {
  var icon: String
  var value: String
  var id: String {
    value
  }
}

enum SubListingSortOption: Sorting {
  case best, hot, new, rising, controversial(TopListingSortOption), top(TopListingSortOption)

  var meta: SortingOption {
    switch self {
    case .best: SortingOption(icon: "trophy", label: "Best", apiValue: "best")
    case let .controversial(range): SortingOption(icon: "figure.fencing", label: "Controversial", apiValue: "controversial/\(range.meta.apiValue)", children: TopListingSortOption.allCases.map(ControversialListingSortOption.init))
    case .hot: SortingOption(icon: "flame", label: "Hot", apiValue: "hot")
    case .new: SortingOption(icon: "newspaper", label: "New", apiValue: "new")
    case .rising: SortingOption(icon: "chart.line.uptrend.xyaxis", label: "Rising", apiValue: "rising")
    case let .top(subOption): SortingOption(icon: subOption.meta.icon, label: "Top", apiValue: "top/\(subOption.meta.apiValue)", children: Array(TopListingSortOption.allCases))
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

  enum TopListingSortOption: String, Sorting, CaseIterable {
    case hour, day, week, month, year, all

    var valueWithParent: (any Sorting)? {
      SubListingSortOption.top(self)
    }

    var meta: SortingOption {
      switch self {
      case .hour: SortingOption(icon: "clock", label: "Hour", apiValue: "hour")
      case .day: SortingOption(icon: "sun.max", label: "Day", apiValue: "day")
      case .week: SortingOption(icon: "clock.arrow.2.circlepath", label: "Week", apiValue: "week")
      case .month: SortingOption(icon: "calendar", label: "Month", apiValue: "month")
      case .year: SortingOption(icon: "globe.americas.fill", label: "Year", apiValue: "year")
      case .all: SortingOption(icon: "arrow.up.circle.badge.clock", label: "All", apiValue: "all")
      }
    }
  }

  struct ControversialListingSortOption: Sorting {
    let range: TopListingSortOption

    init(_ range: TopListingSortOption) {
      self.range = range
    }

    static var allCases: [Self] {
      TopListingSortOption.allCases.map(Self.init)
    }

    var valueWithParent: (any Sorting)? {
      SubListingSortOption.controversial(range)
    }

    var meta: SortingOption {
      range.meta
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

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .best: _ = container.nestedContainer(keyedBy: RangeKeys.self, forKey: .best)
    case .hot: _ = container.nestedContainer(keyedBy: RangeKeys.self, forKey: .hot)
    case .new: _ = container.nestedContainer(keyedBy: RangeKeys.self, forKey: .new)
    case .rising: _ = container.nestedContainer(keyedBy: RangeKeys.self, forKey: .rising)
    case let .controversial(range):
      var nested = container.nestedContainer(keyedBy: RangeKeys.self, forKey: .controversial)
      try nested.encode(range, forKey: .range)
    case let .top(range):
      var nested = container.nestedContainer(keyedBy: RangeKeys.self, forKey: .top)
      try nested.encode(range, forKey: .range)
    }
  }
}

extension SubListingSortOption: CaseIterable {
  static var allCases: [SubListingSortOption] {
    [.best, .hot, .new, .rising, .controversial(.day), .top(.all)]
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
