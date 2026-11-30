import Testing
import UIKit
@testable import HelioKit

@MainActor
struct WindowStateTests {
  @Test func eachWindowKeepsItsOwnNavigation() {
    let first = WindowState()
    let second = WindowState()
    first.nav.activeTab = .inbox
    first.nav[.posts].navigateTo(.reddit(.subFeed(Subreddit(id: "apple"))))
    #expect(second.nav.activeTab == .posts)
    #expect(second.nav[.posts].fullPath.isEmpty)
    #expect(first.commandTargets !== second.commandTargets)
    #expect(first.metrics !== second.metrics)
  }

  @Test func aSubredditRouteOpensItsFeed() {
    let nav = Nav()
    nav.activeTab = .search
    nav.open(.subreddit("apple"))
    #expect(nav.activeTab == .posts)
    #expect(nav[.posts].fullPath == [.reddit(.subFeed(Subreddit(id: "apple")))])
  }

  @Test func aPostRouteOpensThePostOnItsSubredditsFeed() {
    let nav = Nav()
    nav.open(.post(id: "abc123", subreddit: "apple"))
    #expect(nav[.posts].fullPath == [.reddit(.subFeed(Subreddit(id: "apple"))), .reddit(.post(Post(id: "abc123", subID: "apple")))])
  }

  @Test func routesRoundTripForSceneRestoration() throws {
    for route in [WindowRoute.post(id: "abc123", subreddit: "apple"), .subreddit("pics")] {
      let data = try JSONEncoder().encode(route)
      #expect(try JSONDecoder().decode(WindowRoute.self, from: data) == route)
    }
  }
}
