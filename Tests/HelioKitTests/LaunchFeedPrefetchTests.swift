import Defaults
import Foundation
import Testing
@testable import HelioKit

@MainActor
@Suite(.serialized)
struct LaunchFeedPrefetchTests {
  @MainActor
  private final class Launch {
    var endTurn: [@MainActor () -> Void] = []
    var isUnlocked = true
    let account = RedditCredential(apiAppID: "placeholder-app-id", refreshToken: "placeholder-refresh-token")
    let router = Router(id: "window")
    private(set) lazy var prefetch = FeedPrefetch(fetch: { _, _ in .success(Page(items: [], after: nil)) }, credential: { [account] in account }, isUnlocked: { [unowned self] in isUnlocked }, isInBackground: { false }, sleep: { _ in try? await Task.sleep(for: .seconds(60)) })
    private(set) lazy var launch = LaunchFeedPrefetch(prefetch: prefetch, expectedFeed: { .feed(Subreddit(.popular)) }, afterThisTurn: { [unowned self] in endTurn.append($0) })

    func finishTurn() {
      let actions = endTurn
      endTurn = []
      actions.forEach { $0() }
    }

    var requested: Bool {
      let settings = Defaults[.SubredditFeedDefSettings]
      return prefetch.take(.init(account: account.authorizationID, feed: .popular, sort: settings.initialSort(for: .popular), limit: settings.chunkLoadSize, showAll: false)) != nil
    }
  }

  private let app = Launch()

  @Test func openingTheAppRequestsTheLaunchFeed() {
    app.launch.sceneConnects(opensLaunchFeed: true)
    app.launch.appEntersForeground()
    app.finishTurn()
    #expect(app.requested)
  }

  @Test func aBackgroundLaunchRequestsNothingEvenWhenOpenedLater() {
    app.launch.sceneConnects(opensLaunchFeed: true)
    app.finishTurn()
    #expect(!app.requested)
    app.launch.appEntersForeground()
    #expect(!app.requested)
  }

  @Test func aLaunchThatOpensSomethingElseRequestsNothing() {
    app.launch.sceneConnects(opensLaunchFeed: false)
    app.launch.appEntersForeground()
    app.finishTurn()
    #expect(!app.requested)
  }

  @Test func aSecondWindowThatOpensSomethingElseStopsTheRequest() {
    app.launch.sceneConnects(opensLaunchFeed: true)
    app.launch.sceneConnects(opensLaunchFeed: false)
    app.launch.appEntersForeground()
    #expect(!app.requested)
  }

  @Test func aClosedLockRequestsNothing() {
    app.isUnlocked = false
    app.launch.sceneConnects(opensLaunchFeed: true)
    app.launch.appEntersForeground()
    app.isUnlocked = true
    #expect(!app.requested)
  }

  @Test func onlyTheLaunchRequestsTheFeed() {
    app.launch.sceneConnects(opensLaunchFeed: true)
    app.launch.appEntersForeground()
    #expect(app.requested)
    app.launch.appEntersForeground()
    app.launch.sceneConnects(opensLaunchFeed: true)
    app.launch.appEntersForeground()
    #expect(!app.requested)
  }

  @Test func theWindowKeepsTheRequestForTheFeedItChose() {
    app.prefetch.start(for: .feed(Subreddit(.popular)))
    app.router.launch(into: .feed(Subreddit(.popular)))
    app.prefetch.launched(into: app.router)
    #expect(app.requested)
  }

  @Test func theRequestIsDroppedWhenTheWindowOpensSomethingElse() {
    app.prefetch.start(for: .feed(Subreddit(.popular)))
    app.router.navigateTo(.feed(Subreddit(name: "apple")))
    app.prefetch.launched(into: app.router)
    #expect(!app.requested)
  }

  private func keepingSettings(_ body: () throws -> Void) rethrows {
    let behavior = Defaults[.BehaviorDefSettings], general = Defaults[.GeneralDefSettings]
    defer {
      Defaults[.BehaviorDefSettings] = behavior
      Defaults[.GeneralDefSettings] = general
    }
    try body()
  }

  @Test func onlyAChosenLaunchFeedIsExpectedAndOnlyAfterOnboarding() {
    keepingSettings {
      Defaults[.GeneralDefSettings].onboardingState = .dismissed
      Defaults[.BehaviorDefSettings].restoreReadingSession = false
      Defaults[.BehaviorDefSettings].preferenceDefaultFeed = nil
      #expect(LaunchFeedPrefetch.savedLaunchFeed() == nil)
      Defaults[.BehaviorDefSettings].preferenceDefaultFeed = .popular
      #expect(LaunchFeedPrefetch.savedLaunchFeed()?.route == .feed(.popular))
      Defaults[.GeneralDefSettings].onboardingState = .active
      #expect(LaunchFeedPrefetch.savedLaunchFeed() == nil)
    }
  }

  @Test func aSavedReadingSessionOpensInsteadOfTheLaunchFeed() throws {
    try keepingSettings {
      Defaults[.GeneralDefSettings].onboardingState = .dismissed
      Defaults[.GeneralDefSettings].redditCredentialSelectedID = UUID()
      Defaults[.BehaviorDefSettings].preferenceDefaultFeed = .popular
      let account = try #require(RedditCredentialsManager.selectedAccountID)
      ReadingSessionStore.save(ReadingSessionSnapshot(accountID: account, feedName: "apple"), window: nil)
      defer { ReadingSessionStore.clear(accountID: account) }
      Defaults[.BehaviorDefSettings].restoreReadingSession = true
      #expect(LaunchFeedPrefetch.savedLaunchFeed() == nil)
      Defaults[.BehaviorDefSettings].restoreReadingSession = false
      #expect(LaunchFeedPrefetch.savedLaunchFeed()?.route == .feed(.popular))
    }
  }
}
