import Defaults
import UIKit

@MainActor
final class LaunchFeedPrefetch {
  static let shared = LaunchFeedPrefetch()

  private enum Stage {
    case launching, connecting, over
  }

  private var stage = Stage.launching
  private let prefetch: FeedPrefetch
  private let expectedFeed: @MainActor () -> NavEntry?
  private let afterThisTurn: @MainActor (@escaping @MainActor () -> Void) -> Void

  init(
    prefetch: FeedPrefetch = .shared,
    expectedFeed: @escaping @MainActor () -> NavEntry? = LaunchFeedPrefetch.savedLaunchFeed,
    afterThisTurn: @escaping @MainActor (@escaping @MainActor () -> Void) -> Void = { action in Task { action() } },
  ) {
    self.prefetch = prefetch
    self.expectedFeed = expectedFeed
    self.afterThisTurn = afterThisTurn
  }

  func observeLaunch() {
    NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: nil) { [weak self] _ in
      MainActor.assumeIsolated { self?.appEntersForeground() }
    }
  }

  func sceneConnects(opensLaunchFeed: Bool) {
    guard stage != .over else { return }
    stage = opensLaunchFeed ? .connecting : .over
    afterThisTurn { [weak self] in self?.stage = .over }
  }

  func appEntersForeground() {
    guard stage == .connecting else { return }
    stage = .over
    if let feed = expectedFeed() {
      prefetch.start(for: feed)
    }
  }

  static func savedLaunchFeed() -> NavEntry? {
    let settings = Defaults[.BehaviorDefSettings]
    guard let feed = settings.preferenceDefaultFeed, !AppCoordinator.needsOnboarding() else { return nil }
    if settings.restoreReadingSession, let account = RedditCredentialsManager.selectedAccountID, ReadingSessionStore.load(accountID: account, window: nil) != nil {
      return nil
    }
    return SubredditsStack.launchFeed(defaultFeed: feed, showsColumns: false, current: nil, forYouAvailable: RedditAPI.supportsForYou(RedditCredentialsManager.shared.selectedCredential))
  }
}

extension UIScene.ConnectionOptions {
  var opensSomethingElse: Bool {
    !urlContexts.isEmpty || !userActivities.isEmpty || shortcutItem != nil || notificationResponse != nil || handoffUserActivityType != nil
  }
}
