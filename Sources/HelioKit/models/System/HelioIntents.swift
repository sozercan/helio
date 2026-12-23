import AppIntents
import Foundation

public struct HelioKitIntentsPackage: AppIntentsPackage {}

public struct OpenSubredditIntent: AppIntent {
  public static let title: LocalizedStringResource = "Open Subreddit"
  public static let description = IntentDescription("Opens a subreddit in Helio.")
  public static let openAppWhenRun = true

  @Parameter(title: "Subreddit")
  public var name: String

  public init() {}

  public init(name: String) {
    self.name = name
  }

  @MainActor
  public func perform() async throws -> some IntentResult {
    let subreddit = UserCollectionsStore.cleanedSubredditName(name)
    guard !subreddit.isEmpty else { return .result() }
    AppLock.shared.whenUnlocked { WindowState.active.nav.navigateTo(.posts, .reddit(.subFeed(Subreddit.named(subreddit))), true) }
    return .result()
  }
}

public struct OpenInboxIntent: AppIntent {
  public static let title: LocalizedStringResource = "Open Inbox"
  public static let description = IntentDescription("Opens your Reddit inbox in Helio.")
  public static let openAppWhenRun = true

  public init() {}

  @MainActor
  public func perform() async throws -> some IntentResult {
    AppLock.shared.whenUnlocked {
      let nav = WindowState.active.nav
      nav[.inbox].fullPath = []
      nav.activeTab = .inbox
    }
    return .result()
  }
}

public struct SearchRedditIntent: AppIntent {
  public static let title: LocalizedStringResource = "Search Reddit"
  public static let description = IntentDescription("Opens search in Helio.")
  public static let openAppWhenRun = true

  public init() {}

  @MainActor
  public func perform() async throws -> some IntentResult {
    AppLock.shared.whenUnlocked { QuickAction.search.perform() }
    return .result()
  }
}

extension Subreddit {
  static func named(_ name: String) -> Subreddit {
    Subreddit(id: feedsAndSuch.contains(name.lowercased()) ? "/r/\(name)/" : name)
  }
}
