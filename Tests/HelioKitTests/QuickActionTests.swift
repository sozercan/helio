import Testing
import UIKit
@testable import HelioKit

@Suite(.serialized)
@MainActor
struct QuickActionTests {
  @Test func listsSearchSavedAndTheFirstFavoritesOnce() {
    let list = QuickAction.list(favorites: ["apple", "Apple", " ", "pics", "swift"])
    #expect(list == [.search, .saved, .subreddit("apple"), .subreddit("pics")])
  }

  @Test func listsSearchAndSavedWithoutFavorites() {
    #expect(QuickAction.list(favorites: []) == [.search, .saved])
  }

  @Test func shortcutItemsRoundTrip() {
    for action in [QuickAction.search, .saved, .subreddit("apple")] {
      #expect(QuickAction(action.shortcutItem) == action)
    }
  }

  @Test func subredditItemsCarryTheSubredditName() {
    let item = QuickAction.subreddit("swift").shortcutItem
    #expect(item.userInfo?["name"] as? String == "swift")
    #expect(item.localizedTitle == "r/swift")
  }

  @Test func readsItemsFromOlderVersions() {
    #expect(QuickAction(UIApplicationShortcutItem(type: "Search", localizedTitle: "Search")) == .search)
    #expect(QuickAction(UIApplicationShortcutItem(type: "Saved", localizedTitle: "Saved")) == .saved)
    #expect(QuickAction(UIApplicationShortcutItem(type: "subFav", localizedTitle: "apple", localizedSubtitle: nil, icon: nil, userInfo: ["name": "sub" as NSString])) == .subreddit("apple"))
  }

  @Test func subredditActionOpensTheFeedInPosts() {
    let nav = Nav()
    nav[.posts].firstSelected = .reddit(.subFeed(Subreddit(name: "pics")))
    nav[.posts].navigateTo(.reddit(.user(User(name: "someone"))))
    QuickAction.subreddit("apple").perform(on: nav) { Subreddit(name: $0) }
    #expect(nav.activeTab == .posts)
    #expect(nav[.posts].fullPath == [.reddit(.subFeed(Subreddit(name: "apple")))])
  }

  @Test func subredditActionClosesScreensOnTheSameFeed() {
    let nav = Nav()
    nav[.posts].firstSelected = .reddit(.subFeed(Subreddit(name: "apple")))
    nav[.posts].navigateTo(.reddit(.user(User(name: "someone"))))
    QuickAction.subreddit("apple").perform(on: nav) { Subreddit(name: $0) }
    #expect(nav[.posts].fullPath == [.reddit(.subFeed(Subreddit(name: "apple")))])
  }

  @Test func searchActionOpensSearchAtItsRoot() {
    let nav = Nav()
    nav.activeTab = .posts
    nav[.search].navigateTo(.reddit(.user(User(name: "someone"))))
    QuickAction.search.perform(on: nav) { Subreddit(name: $0) }
    #expect(nav.activeTab == .search)
    #expect(nav[.search].fullPath.isEmpty)
  }

  @Test func searchActionAsksForTheFieldEachTime() {
    let nav = Nav()
    let before = nav.searchFocusRequest
    QuickAction.search.perform(on: nav) { Subreddit(name: $0) }
    QuickAction.search.perform(on: nav) { Subreddit(name: $0) }
    #expect(nav.searchFocusRequest == before + 2)
  }
}
