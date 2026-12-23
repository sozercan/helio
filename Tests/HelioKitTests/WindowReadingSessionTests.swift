import Defaults
import Foundation
import Testing
@testable import HelioKit

struct ReadingSessionStoreTests {
  private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
    let suite = "helio.test.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try body(defaults)
  }

  private func session(_ feedName: String, _ account: UUID) -> ReadingSessionSnapshot {
    ReadingSessionSnapshot(accountID: account, feedName: feedName, savedAt: Date(timeIntervalSince1970: 1_700_000_000))
  }

  @Test func eachWindowKeepsItsOwnPlaceAndANewWindowGetsTheLatest() throws {
    try withDefaults { defaults in
      let account = UUID()
      ReadingSessionStore.save(session("swift", account), window: "first", defaults: defaults)
      ReadingSessionStore.save(session("apple", account), window: "second", defaults: defaults)
      #expect(ReadingSessionStore.load(accountID: account, window: "first", defaults: defaults)?.feedName == "swift")
      #expect(ReadingSessionStore.load(accountID: account, window: "second", defaults: defaults)?.feedName == "apple")
      #expect(ReadingSessionStore.load(accountID: account, window: "new", defaults: defaults)?.feedName == "apple")
      #expect(ReadingSessionStore.load(accountID: UUID(), window: "first", defaults: defaults) == nil)
    }
  }

  @Test func theSessionSavedByAnOlderVersionIsTheFirstWindowsPlace() throws {
    try withDefaults { defaults in
      let account = UUID()
      let stored = """
      {"\(account.uuidString)":{"accountID":"\(account.uuidString)","feedName":"swift","savedAt":700000000,"openPost":{"id":"abc123","subreddit":"swift"},"scrollAnchorID":"abc99"}}
      """
      defaults.set(Data(stored.utf8), forKey: "Helio.ReadingSessionSnapshots.v1")
      let restored = try #require(ReadingSessionStore.load(accountID: account, window: "first", defaults: defaults))
      #expect(restored.feedName == "swift")
      #expect(restored.openPost == PostRef(postID: "abc123", subreddit: "swift"))
      #expect(restored.scrollAnchorID == "abc99")
      #expect(ReadingSessionStore.windowSession(accountID: account, window: "first", defaults: defaults) == nil)
    }
  }

  @Test func forgettingAnAccountOrAWindowLeavesTheOthers() throws {
    try withDefaults { defaults in
      let account = UUID(), other = UUID()
      for window in ["first", "second"] {
        ReadingSessionStore.save(session("swift", account), window: window, defaults: defaults)
        ReadingSessionStore.save(session("apple", other), window: window, defaults: defaults)
      }
      ReadingSessionStore.clear(accountID: account, defaults: defaults)
      for window in ["first", "second", "new"] {
        #expect(ReadingSessionStore.load(accountID: account, window: window, defaults: defaults) == nil)
        #expect(ReadingSessionStore.load(accountID: other, window: window, defaults: defaults)?.feedName == "apple")
      }
      ReadingSessionStore.clear(windows: ["first"], defaults: defaults)
      #expect(ReadingSessionStore.windowSession(accountID: other, window: "first", defaults: defaults) == nil)
      #expect(ReadingSessionStore.windowSession(accountID: other, window: "second", defaults: defaults) != nil)
      ReadingSessionStore.clearAll(defaults: defaults)
      #expect(ReadingSessionStore.load(accountID: other, window: "second", defaults: defaults) == nil)
    }
  }
}

@MainActor
@Suite(.serialized)
struct WindowReadingSessionTests {
  private func restoringSessions(_ body: (UUID) throws -> Void) rethrows {
    let settings = Defaults[.GeneralDefSettings], behavior = Defaults[.BehaviorDefSettings]
    let account = UUID()
    Defaults[.GeneralDefSettings].redditCredentialSelectedID = account
    Defaults[.BehaviorDefSettings].restoreReadingSession = true
    defer {
      ReadingSessionStore.clear(accountID: account)
      ReadingSessionStore.clear(windows: ["first", "second"])
      Defaults[.GeneralDefSettings] = settings
      Defaults[.BehaviorDefSettings] = behavior
    }
    try body(account)
  }

  private func window(_ sceneID: String) -> WindowState {
    let window = WindowState()
    window.connect(sceneID: sceneID)
    return window
  }

  @Test func twoWindowsRestoreTheirOwnPlaces() {
    restoringSessions { account in
      let first = window("first"), second = window("second")
      first.nav[.posts].firstSelected = .feed(Subreddit(name: "swift"))
      first.nav[.posts].navigateTo(.post(Post(id: "abc123", subreddit: "swift")))
      second.nav[.posts].firstSelected = .feed(Subreddit(name: "apple"))
      second.nav.saveScrollAnchor("abc99", in: "apple")

      let firstAgain = window("first").nav.readingSession(for: account)
      #expect(firstAgain?.feedName == "swift")
      #expect(firstAgain?.openPost == PostRef(postID: "abc123", subreddit: "swift"))
      #expect(firstAgain?.scrollAnchorID == nil)
      let secondAgain = window("second").nav.readingSession(for: account)
      #expect(secondAgain?.feedName == "apple")
      #expect(secondAgain?.openPost == nil)
      #expect(secondAgain?.scrollAnchorID == "abc99")
    }
  }

  @Test func aRestoredWindowReturnsToItsPlaceNotToTheRouteItWasOpenedWith() {
    restoringSessions { account in
      let opened = window("first")
      opened.open(.feed(Feed(named: "swift")))
      #expect(opened.nav[.posts].fullPath == [.feed(Subreddit(name: "swift"))])
      opened.nav[.posts].firstSelected = .feed(Subreddit(name: "apple"))

      let restored = WindowState()
      restored.open(.feed(Feed(named: "swift")))
      restored.connect(sceneID: "first")
      #expect(restored.nav[.posts].fullPath.isEmpty)
      #expect(restored.nav.readingSession(for: account)?.feedName == "apple")
      restored.open(.feed(Feed(named: "pics")))
      #expect(restored.nav[.posts].fullPath == [.feed(Subreddit(name: "pics"))])
    }
  }

  @Test func turningRestoreOnSavesWhereEachWindowIs() {
    restoringSessions { account in
      Defaults[.BehaviorDefSettings].restoreReadingSession = false
      let first = window("first")
      first.nav[.posts].firstSelected = .feed(Subreddit(name: "swift"))
      #expect(ReadingSessionStore.load(accountID: account, window: "first") == nil)
      Defaults[.BehaviorDefSettings].restoreReadingSession = true
      first.nav.saveReadingSessions()
      #expect(ReadingSessionStore.windowSession(accountID: account, window: "first")?.feedName == "swift")
    }
  }

  @Test func loggingOutForgetsTheAccountsPlaceInEveryWindow() {
    restoringSessions { account in
      let first = window("first"), second = window("second")
      first.nav[.posts].firstSelected = .feed(Subreddit(name: "swift"))
      second.nav[.posts].firstSelected = .feed(Subreddit(name: "apple"))
      AccountOwners.forgetState(of: RedditCredential(id: account))
      for nav in [first.nav, second.nav, window("first").nav] {
        #expect(nav.readingSession(for: account) == nil)
      }
    }
  }
}
