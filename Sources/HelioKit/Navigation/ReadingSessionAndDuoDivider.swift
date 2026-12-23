import CoreData
import Defaults
import Foundation

struct ReadingSessionPostRef: Equatable, Codable, Sendable {
  let postID: String
  let subreddit: String
}

struct ReadingSessionSnapshot: Equatable, Codable, Sendable {
  let accountID: UUID
  let feedName: String
  let savedAt: Date
  let openPost: ReadingSessionPostRef?
  let scrollAnchorID: String?

  init(
    accountID: UUID,
    feedName: String,
    savedAt: Date,
    openPost: ReadingSessionPostRef? = nil,
    scrollAnchorID: String? = nil,
  ) {
    self.accountID = accountID
    self.feedName = feedName
    self.savedAt = savedAt
    self.openPost = openPost
    self.scrollAnchorID = scrollAnchorID
  }
}

enum ReadingSessionStore {
  private static let storageKey = "Helio.ReadingSessionSnapshots.v1"
  private static let builtInPrefix = "feed:"
  private static let multiPrefix = "multi:"

  static func save(
    feedName: String,
    accountID: UUID,
    openPost: ReadingSessionPostRef? = nil,
    scrollAnchorID: String? = nil,
    defaults: UserDefaults = .standard,
    now: Date = Date(),
  ) {
    let normalized = feedName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !normalized.isEmpty else { return }
    var snapshots = loadAll(defaults: defaults)
    let existing = snapshots[accountID.uuidString]
    let resolvedAnchor = scrollAnchorID ?? (existing?.feedName == normalized ? existing?.scrollAnchorID : nil)
    snapshots[accountID.uuidString] = ReadingSessionSnapshot(
      accountID: accountID,
      feedName: normalized,
      savedAt: now,
      openPost: openPost,
      scrollAnchorID: resolvedAnchor,
    )
    if let data = try? JSONEncoder().encode(snapshots) {
      defaults.set(data, forKey: storageKey)
    }
  }

  static func updateScrollAnchor(
    _ anchorID: String?,
    forFeed feedName: String,
    accountID: UUID?,
    defaults: UserDefaults = .standard,
    now: Date = Date(),
  ) {
    guard let accountID else { return }
    let normalized = feedName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !normalized.isEmpty else { return }
    var snapshots = loadAll(defaults: defaults)
    guard let existing = snapshots[accountID.uuidString], existing.feedName == normalized else {
      return
    }
    snapshots[accountID.uuidString] = ReadingSessionSnapshot(
      accountID: accountID,
      feedName: existing.feedName,
      savedAt: now,
      openPost: existing.openPost,
      scrollAnchorID: anchorID,
    )
    if let data = try? JSONEncoder().encode(snapshots) {
      defaults.set(data, forKey: storageKey)
    }
  }

  static func load(accountID: UUID?, defaults: UserDefaults = .standard) -> ReadingSessionSnapshot? {
    guard let accountID else { return nil }
    return loadAll(defaults: defaults)[accountID.uuidString]
  }

  static func clear(accountID: UUID, defaults: UserDefaults = .standard) {
    var snapshots = loadAll(defaults: defaults)
    guard snapshots.removeValue(forKey: accountID.uuidString) != nil, let data = try? JSONEncoder().encode(snapshots) else { return }
    defaults.set(data, forKey: storageKey)
  }

  static func clearAll(defaults: UserDefaults = .standard) {
    defaults.removeObject(forKey: storageKey)
  }

  static func feedIdentifier(for dest: Router.NavDest) -> String? {
    switch dest {
    case .reddit(.subFeed):
      return dest.subredditFeedName
    case let .reddit(.multiFeed(multi)):
      let path = (multi.data?.path ?? multi.id).trimmingCharacters(in: .whitespacesAndNewlines)
      guard !path.isEmpty else { return nil }
      return "\(multiPrefix)\(path)"
    default:
      return nil
    }
  }

  static func postReference(for dest: Router.NavDest) -> ReadingSessionPostRef? {
    switch dest {
    case let .reddit(.post(post)), let .reddit(.postHighlighted(post, _)):
      let sub = post.data?.subreddit ?? post.helioData?.subreddit?.rawSubredditName ?? ""
      guard !post.id.isEmpty, !sub.isEmpty else { return nil }
      return ReadingSessionPostRef(postID: post.id, subreddit: sub)
    default:
      return nil
    }
  }

  static func latestPostReference(in path: [Router.NavDest]) -> ReadingSessionPostRef? {
    let tail: ArraySlice<Router.NavDest> = if let lastFeedIndex = path.lastIndex(where: { feedIdentifier(for: $0) != nil }) {
      path[(lastFeedIndex + 1)...]
    } else {
      path[...]
    }
    return tail.last(where: { postReference(for: $0) != nil }).flatMap(postReference(for:))
  }

  static func latestFeedName(in path: [Router.NavDest]) -> String? {
    path.last(where: { feedIdentifier(for: $0) != nil }).flatMap(feedIdentifier(for:))
  }

  static func saveCurrentFeed(
    in path: [Router.NavDest],
    accountID: UUID?,
    defaults: UserDefaults = .standard,
    now: Date = Date(),
  ) {
    guard let accountID, let feedName = latestFeedName(in: path) else { return }
    save(
      feedName: feedName,
      accountID: accountID,
      openPost: latestPostReference(in: path),
      defaults: defaults,
      now: now,
    )
  }

  static func postDestination(for ref: ReadingSessionPostRef) -> Router.NavDest? {
    guard !ref.postID.isEmpty, !ref.subreddit.isEmpty else { return nil }
    let post = Post(id: ref.postID, subID: ref.subreddit)
    return .reddit(.post(post))
  }

  static func destination(
    forSavedFeedName savedName: String,
    accountID: UUID? = Defaults[.GeneralDefSettings].redditCredentialSelectedID,
    resolveSubreddit: (String) -> Subreddit = { resolveOrdinarySubreddit(named: $0) },
    resolveMulti: (String, UUID?) -> Multi? = { cachedMulti(path: $0, accountID: $1) },
  ) -> Router.NavDest? {
    let trimmed = savedName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if trimmed.hasPrefix(builtInPrefix) {
      let builtInID = String(trimmed.dropFirst(builtInPrefix.count))
      guard !builtInID.isEmpty else { return nil }
      return .reddit(.subFeed(Subreddit(id: builtInID)))
    }
    if trimmed.hasPrefix(multiPrefix) {
      let multiPath = String(trimmed.dropFirst(multiPrefix.count))
      guard !multiPath.isEmpty, let multi = resolveMulti(multiPath, accountID) else { return nil }
      return .reddit(.multiFeed(multi))
    }
    return .reddit(.subFeed(resolveSubreddit(trimmed)))
  }

  static func resolveOrdinarySubreddit(
    named name: String,
    lookupCached: (String) -> Subreddit = QuickAction.cachedSubreddit(named:),
  ) -> Subreddit {
    let sub = lookupCached(name)
    if sub.data == nil, builtInFeedIDs.contains(sub.id) {
      return Subreddit(id: "/r/\(name)/")
    }
    return sub
  }

  static func cachedMulti(
    path: String,
    accountID: UUID?,
    context: NSManagedObjectContext = PersistenceController.shared.container.viewContext,
  ) -> Multi? {
    guard let accountID else { return nil }
    let request = CachedMulti.fetchRequest()
    request.predicate = NSPredicate(format: "helioCredentialID == %@ AND path =[c] %@", accountID as CVarArg, path)
    request.fetchLimit = 1
    guard let cached = context.performAndWait({ try? context.fetch(request).first }) else { return nil }
    return Multi(data: MultiData(entity: cached))
  }

  private static func loadAll(defaults: UserDefaults) -> [String: ReadingSessionSnapshot] {
    guard
      let data = defaults.data(forKey: storageKey),
      let decoded = try? JSONDecoder().decode([String: ReadingSessionSnapshot].self, from: data)
    else { return [:] }
    return decoded
  }
}

enum DuoSplitDividerGeometry {
  static let minPaneWidth: CGFloat = 320
  static let dividerWidth: CGFloat = 14
  static let snapShares: [CGFloat] = [1.0 / 3.0, 0.4, 0.5, 0.6]
  static let snapTolerancePoints: CGFloat = 6
  static let defaultShareKey = "Helio.DuoDividerFeedShare"

  static func availablePaneWidth(totalWidth: CGFloat) -> CGFloat {
    max(0, totalWidth - dividerWidth)
  }

  static func canResize(totalWidth: CGFloat) -> Bool {
    availablePaneWidth(totalWidth: totalWidth) >= minPaneWidth * 2
  }

  static func clampedWidth(_ proposed: CGFloat, totalWidth: CGFloat) -> CGFloat {
    let available = availablePaneWidth(totalWidth: totalWidth)
    let maxWidth = max(minPaneWidth, available - minPaneWidth)
    return min(max(proposed, minPaneWidth), maxWidth)
  }

  static func share(forWidth width: CGFloat, totalWidth: CGFloat) -> CGFloat {
    let available = availablePaneWidth(totalWidth: totalWidth)
    guard available > 0 else { return 0.5 }
    return clampedWidth(width, totalWidth: totalWidth) / available
  }

  static func snappedShare(forWidth width: CGFloat, totalWidth: CGFloat) -> CGFloat {
    let available = availablePaneWidth(totalWidth: totalWidth)
    guard available > 0 else { return 0.5 }
    let clamped = clampedWidth(width, totalWidth: totalWidth)
    for landmark in snapShares {
      let targetWidth = available * landmark
      guard targetWidth >= minPaneWidth, available - targetWidth >= minPaneWidth else { continue }
      if abs(clamped - targetWidth) <= snapTolerancePoints {
        return landmark
      }
    }
    return clamped / available
  }

  static func resolvedFeedWidth(
    savedShare: CGFloat?,
    totalWidth: CGFloat,
    defaultWidth: CGFloat?,
  ) -> CGFloat? {
    guard canResize(totalWidth: totalWidth) else {
      return defaultWidth
    }
    guard let savedShare, savedShare.isFinite, savedShare > 0, savedShare < 1 else {
      return defaultWidth.map { clampedWidth($0, totalWidth: totalWidth) }
    }
    let available = availablePaneWidth(totalWidth: totalWidth)
    return clampedWidth(available * savedShare, totalWidth: totalWidth)
  }

  static func dragOffset(
    forBaseWidth baseWidth: CGFloat,
    translation: CGFloat,
    totalWidth: CGFloat,
  ) -> CGFloat {
    let clampedBase = clampedWidth(baseWidth, totalWidth: totalWidth)
    let targetWidth = clampedWidth(clampedBase + translation, totalWidth: totalWidth)
    return targetWidth - clampedBase
  }
}
