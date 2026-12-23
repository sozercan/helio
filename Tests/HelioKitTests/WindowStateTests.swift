import Testing
import UIKit
@testable import HelioKit

@MainActor
struct WindowStateTests {
  @Test func eachWindowKeepsItsOwnNavigation() {
    let first = WindowState()
    let second = WindowState()
    first.nav.activeTab = .inbox
    first.nav[.posts].navigateTo(.reddit(.subFeed(Subreddit(name: "apple"))))
    #expect(second.nav.activeTab == .posts)
    #expect(second.nav[.posts].fullPath.isEmpty)
    #expect(first.commandTargets !== second.commandTargets)
    #expect(first.metrics !== second.metrics)
  }

  @Test func navigationFromBeforeTheWindowOpenedWinsOverItsRestoredRoute() {
    let window = WindowState(preparedBeforeWindow: true)
    window.nav[.inbox].fullPath = []
    window.nav.activeTab = .inbox
    window.open(.post(id: "abc123", subreddit: "apple"))
    #expect(window.nav.activeTab == .inbox)
    #expect(window.nav[.posts].fullPath.isEmpty)
    window.open(.subreddit("apple"))
    #expect(window.nav.activeTab == .posts)
    #expect(window.nav[.posts].fullPath == [.reddit(.subFeed(Subreddit(name: "apple")))])
  }

  @Test func aNewWindowOpensItsRoute() {
    let window = WindowState()
    window.open(.subreddit("apple"))
    #expect(window.nav[.posts].fullPath == [.reddit(.subFeed(Subreddit(name: "apple")))])
  }

  @Test func aSubredditRouteOpensItsFeed() {
    let nav = Nav()
    nav.activeTab = .search
    nav.open(.subreddit("apple"))
    #expect(nav.activeTab == .posts)
    #expect(nav[.posts].fullPath == [.reddit(.subFeed(Subreddit(name: "apple")))])
  }

  @Test func aPostRouteOpensThePostOnItsSubredditsFeed() {
    let nav = Nav()
    nav.open(.post(id: "abc123", subreddit: "apple"))
    #expect(nav[.posts].fullPath == [.reddit(.subFeed(Subreddit(name: "apple"))), .reddit(.post(Post(id: "abc123", subreddit: "apple")))])
  }

  @Test func routesRoundTripForSceneRestoration() throws {
    for route in [WindowRoute.post(id: "abc123", subreddit: "apple"), .subreddit("pics")] {
      let data = try JSONEncoder().encode(route)
      #expect(try JSONDecoder().decode(WindowRoute.self, from: data) == route)
    }
  }
}
