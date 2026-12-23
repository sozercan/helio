import CoreData
import Defaults
import Foundation

struct ReadingSessionSnapshot: Equatable, Codable, Sendable {
  let accountID: UUID
  let feedName: String
  let savedAt: Date
  let openPost: PostRef?
  var scrollAnchorID: String?

  init(
    accountID: UUID,
    feedName: String,
    savedAt: Date,
    openPost: PostRef? = nil,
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
  private static let latestKey = "Helio.ReadingSessionSnapshots.v1"
  private static let windowsKey = "Helio.WindowReadingSessions.v1"
  private static let builtInPrefix = "feed:"
  private static let multiPrefix = "multi:"

  static func save(_ snapshot: ReadingSessionSnapshot, window: String?, defaults: UserDefaults = .standard) {
    let account = snapshot.accountID.uuidString
    update([String: ReadingSessionSnapshot].self, latestKey, defaults) { $0[account] = snapshot }
    if let window {
      update([String: [String: ReadingSessionSnapshot]].self, windowsKey, defaults) { $0[window, default: [:]][account] = snapshot }
    }
  }

  static func load(accountID: UUID, window: String?, defaults: UserDefaults = .standard) -> ReadingSessionSnapshot? {
    windowSession(accountID: accountID, window: window, defaults: defaults)
      ?? stored([String: ReadingSessionSnapshot].self, latestKey, defaults)?[accountID.uuidString]
  }

  static func windowSession(accountID: UUID, window: String?, defaults: UserDefaults = .standard) -> ReadingSessionSnapshot? {
    window.flatMap { stored([String: [String: ReadingSessionSnapshot]].self, windowsKey, defaults)?[$0]?[accountID.uuidString] }
  }

  static func clear(accountID: UUID, defaults: UserDefaults = .standard) {
    update([String: ReadingSessionSnapshot].self, latestKey, defaults) { $0[accountID.uuidString] = nil }
    update([String: [String: ReadingSessionSnapshot]].self, windowsKey, defaults) { windows in
      windows = windows.mapValues { $0.filter { $0.key != accountID.uuidString } }
    }
  }

  static func clear(windows closed: [String], defaults: UserDefaults = .standard) {
    update([String: [String: ReadingSessionSnapshot]].self, windowsKey, defaults) { windows in
      closed.forEach { windows[$0] = nil }
    }
  }

  static func clearAll(defaults: UserDefaults = .standard) {
    defaults.removeObject(forKey: latestKey)
    defaults.removeObject(forKey: windowsKey)
  }

  static func feedIdentifier(for dest: NavEntry) -> String? {
    switch dest.route {
    case let .feed(feed):
      return feed.name?.key ?? "\(builtInPrefix)\(feed.key)"
    case let .multi(multi):
      let path = multi.path.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !path.isEmpty else { return nil }
      return "\(multiPrefix)\(path)"
    default:
      return nil
    }
  }

  static func postReference(for dest: NavEntry) -> PostRef? {
    guard let ref = dest.route.post else { return nil }
    let shown = PostRef(dest.post(ref))
    return ref.id.bareID.isEmpty || shown.subreddit == nil ? nil : shown
  }

  static func latestPostReference(in path: [NavEntry]) -> PostRef? {
    let tail: ArraySlice<NavEntry> = if let lastFeedIndex = path.lastIndex(where: { feedIdentifier(for: $0) != nil }) {
      path[(lastFeedIndex + 1)...]
    } else {
      path[...]
    }
    return tail.last(where: { postReference(for: $0) != nil }).flatMap(postReference(for:))
  }

  static func latestFeedName(in path: [NavEntry]) -> String? {
    path.last(where: { feedIdentifier(for: $0) != nil }).flatMap(feedIdentifier(for:))
  }

  static func postDestination(for ref: PostRef) -> NavEntry? {
    guard !ref.id.bareID.isEmpty, ref.subreddit != nil else { return nil }
    return NavEntry(.post(ref))
  }

  static func destination(
    forSavedFeedName savedName: String,
    accountID: UUID? = RedditCredentialsManager.selectedAccountID,
    resolveSubreddit: (String) -> Subreddit = QuickAction.cachedSubreddit(named:),
    resolveMulti: (String, UUID?) -> Multi? = { cachedMulti(path: $0, accountID: $1) },
  ) -> NavEntry? {
    let trimmed = savedName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if trimmed.hasPrefix(builtInPrefix) {
      return Feed(key: String(trimmed.dropFirst(builtInPrefix.count))).map { .feed(Subreddit($0)) }
    }
    if trimmed.hasPrefix(multiPrefix) {
      let multiPath = String(trimmed.dropFirst(multiPrefix.count))
      guard !multiPath.isEmpty, let multi = resolveMulti(multiPath, accountID) else { return nil }
      return .multi(multi)
    }
    return SubredditName(trimmed).map { .feed(resolveSubreddit($0.name)) }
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

  private static func stored<Value: Decodable>(_ type: Value.Type, _ key: String, _ defaults: UserDefaults) -> Value? {
    defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
  }

  private static func update<Value: Codable>(_ type: [String: Value].Type, _ key: String, _ defaults: UserDefaults, _ change: (inout [String: Value]) -> Void) {
    var value = stored(type, key, defaults) ?? [:]
    change(&value)
    if let data = try? JSONEncoder().encode(value) {
      defaults.set(data, forKey: key)
    }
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
