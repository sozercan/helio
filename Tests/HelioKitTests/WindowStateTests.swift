import Testing
import UIKit
@testable import HelioKit

@MainActor
struct WindowStateTests {
  @Test func eachWindowKeepsItsOwnNavigation() {
    let first = WindowState()
    let second = WindowState()
    first.nav.activeTab = .inbox
    first.nav[.posts].navigateTo(.feed(Subreddit(name: "apple")))
    #expect(second.nav.activeTab == .posts)
    #expect(second.nav[.posts].fullPath.isEmpty)
    #expect(first.commandTargets !== second.commandTargets)
    #expect(first.metrics !== second.metrics)
  }

  @Test func navigationFromBeforeTheWindowOpenedWinsOverItsRestoredRoute() {
    let window = WindowState(preparedBeforeWindow: true)
    window.nav[.inbox].fullPath = []
    window.nav.activeTab = .inbox
    window.open(.post(PostRef(postID: "abc123", subreddit: "apple")))
    window.connect(sceneID: "window")
    #expect(window.nav.activeTab == .inbox)
    #expect(window.nav[.posts].fullPath.isEmpty)
    window.open(.feed(Feed(named: "apple")))
    #expect(window.nav.activeTab == .posts)
    #expect(window.nav[.posts].fullPath == [.feed(Subreddit(name: "apple"))])
  }

  @Test func aNewWindowOpensItsRoute() {
    let window = WindowState()
    window.open(.feed(Feed(named: "apple")))
    window.connect(sceneID: "window")
    #expect(window.nav[.posts].fullPath == [.feed(Subreddit(name: "apple"))])
  }

  @Test func aSubredditRouteOpensItsFeed() {
    let nav = Nav()
    nav.activeTab = .search
    nav.open(.feed(Feed(named: "apple")))
    #expect(nav.activeTab == .posts)
    #expect(nav[.posts].fullPath == [.feed(Subreddit(name: "apple"))])
  }

  @Test func aPostRouteOpensThePostOnItsSubredditsFeed() {
    let nav = Nav()
    nav.open(.post(PostRef(postID: "abc123", subreddit: "apple")))
    #expect(nav[.posts].fullPath == [.feed(Subreddit(name: "apple")), .post(Post(id: "abc123", subreddit: "apple"))])
  }
}
