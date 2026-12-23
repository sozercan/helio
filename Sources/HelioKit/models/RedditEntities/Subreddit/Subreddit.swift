import CoreData
import Defaults
import Foundation
import SwiftData
import SwiftUI
import Synchronization

typealias Subreddit = GenericRedditEntity<SubredditData, AnyHashable>

extension Subreddit {
  convenience init(data: T) {
    self.init(identity: data.identity, data: data)
  }

  convenience init(_ feed: Feed) {
    self.init(identity: feed)
  }

  convenience init(name: String) {
    self.init(identity: Feed(named: name))
  }

  var feed: Feed {
    identity
  }

  var name: SubredditName? {
    data?.display_name.flatMap { SubredditName($0) } ?? feed.name
  }

  var iconKit: SubredditIconKit {
    data?.subredditIconKit ?? SubredditIconKit(url: nil, initialLetter: String((name?.name ?? "").prefix(1)).uppercased(), color: "828282")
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
    if let name = feed.community, let data = await RedditAPI.shared.fetchSub(name)?.data {
      await MainActor.run {
        withAnimation {
          self.data = data
        }
      }
      SubredditFeedDefSettings.learnSubredditNames([data.name: name])
    }
  }

  func loadIfNeeded() async {
    guard data == nil, let name = feed.community else { return }
    if let data = await RedditInfoLoader.shared.subreddit(name) {
      await MainActor.run {
        self.data = data
      }
      SubredditFeedDefSettings.learnSubredditNames([data.name: name])
    }
  }

  private static let flairsFetched = Mutex<Set<SubredditName>>([])

  func fetchAndCacheFlairs() async {
    guard let name = feed.community, Self.flairsFetched.withLock({ $0.insert(name).inserted }) else { return }
    guard let flairs = await RedditAPI.shared.getFlairs(name.name) else {
      Self.flairsFetched.withLock { _ = $0.remove(name) }
      return
    }
    let context = PersistenceController.shared.container.viewContext
    await context.perform { CachedFilter.store(flairs, for: name, in: context) }
  }

  func fetchRules() async -> RedditAPI.FetchSubRulesResponse? {
    guard let name = feed.community else { return nil }
    return await RedditAPI.shared.fetchSubRules(name)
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
    guard !flairs.isEmpty, let name = feed.community else { return }
    let context = PersistenceController.shared.container.newBackgroundContext()
    await context.perform {
      let fetchRequest = CachedFilter.fetchRequest()
      fetchRequest.predicate = CachedFilter.predicate(for: name)
      let existing = Set(((try? context.fetch(fetchRequest)) ?? []).compactMap(\.text))
      let new = flairs.filter { !existing.contains($0.key) }
      guard !new.isEmpty else { return }
      for (text, colors) in new {
        let newFilter = CachedFilter(context: context)
        newFilter.subID = name.key
        newFilter.type = .modFlair
        newFilter.text = text
        newFilter.textColor = colors.textColor
        newFilter.bgColor = colors.bgColor
      }
      try? context.save()
    }
  }

  func fetchPosts(sort: SubListingSortOption = .best, after: String? = nil, searchText: String? = nil, contentWidth: CGFloat = .screenW, flair: String? = nil, limit: Int = Defaults[.SubredditFeedDefSettings].chunkLoadSize, altCredential: RedditCredential? = nil, visibility: PostVisibility = PostVisibility(), layoutScope: PostLayoutScope? = nil) async -> ([RedditEntityType]?, String?)? {
    if feed == .discover {
      guard let (subs, next) = await RedditAPI.shared.fetchPopularSubreddits(after: after, limit: limit, altCredential: altCredential) else { return nil }
      let entities = Self.discoverEntities(subs)
      visibility.tally.add(subs.count - entities.count)
      return (entities, next)
    }
    let showAll = Defaults[.SubredditFeedDefSettings].showHiddenPerSubreddit[feed] ?? false
    let response = if feed == .forYou {
      await RedditAPI.shared.fetchForYouPosts(after: after, altCredential: altCredential, visibility: visibility)
    } else if flair == nil, searchText == nil {
      await RedditAPI.shared.fetchSubPosts(feed, limit: limit, sort: sort, after: after, showAll: showAll, altCredential: altCredential)
    } else {
      await RedditAPI.shared.searchInSubreddit(feed, RedditAPI.AdvancedPostsSearch(after: after, flairs: flair == nil ? nil : [flair!], searchQuery: searchText, sortOption: sort, limit: limit), altCredential: altCredential)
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
            visibility.hides(postData) ? nil : .post(.init(data: postData, sub: self, layoutScope: layoutScope, contentWidth: contentWidth))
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
        }), sub: self, layoutScope: layoutScope, contentWidth: contentWidth).map { .post($0) }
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
