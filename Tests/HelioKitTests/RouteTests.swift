import Foundation
import Testing
@testable import HelioKit

struct RouteTests {
  private static let routes: [Route] = [
    .feed(.home), .feed(Feed(named: "AskReddit")), .feed(Feed(named: "apple+swift")), .subredditInfo(Feed(named: "apple")),
    .multi(MultiPath("/user/someone/m/tech/")), .multiInfo(MultiPath("/user/someone/m/tech/")),
    .post(PostRef(postID: "abc123", subreddit: "apple")), .post(PostRef(postID: "abc123", subreddit: nil, comment: ThingID(.comment, "def"))),
    .user(Username("Someone")), .friends, .modQueue, .recentlyRead, .setting(.themeGallery), .web(URL(string: "https://example.com/a")!),
  ]

  @Test(arguments: routes)
  func everyRouteRoundTrips(_ route: Route) throws {
    let decoded = try JSONDecoder().decode(Route.self, from: JSONEncoder().encode(route))
    #expect(decoded == route)
    #expect("\(decoded)" == "\(route)")
  }

  @Test func windowsSavedByOlderVersionsStillOpen() throws {
    let post = try JSONDecoder().decode(Route.self, from: Data(#"{"post":{"id":"abc123","subreddit":"apple"}}"#.utf8))
    #expect(post == .post(PostRef(postID: "abc123", subreddit: "apple")))
    #expect(post.post?.subreddit == "apple")
    let feed = try JSONDecoder().decode(Route.self, from: Data(#"{"subreddit":{"_0":"AskReddit"}}"#.utf8))
    #expect(feed == .feed(.subreddit("askreddit")))
  }

  @Test func anUnreadableRouteFailsToDecode() {
    for json in ["{}", #"{"post":{"subreddit":"apple"}}"#, #"{"feed":"nowhere"}"#, #"{"screen":"nowhere"}"#] {
      #expect(throws: DecodingError.self) { try JSONDecoder().decode(Route.self, from: Data(json.utf8)) }
    }
  }

  @Test func aPostIsTheSameRouteWhicheverSubredditItWasFoundUnder() {
    #expect(PostRef(postID: "abc", subreddit: "apple") == PostRef(postID: "abc", subreddit: nil))
    #expect(PostRef(postID: "abc", subreddit: "apple") != PostRef(postID: "abc", subreddit: "apple", comment: ThingID(.comment, "c")))
  }
}

@MainActor
struct NavEntryTests {
  private final class Model {}
  private final class Stack {}

  private let router = Router(id: "test")
  private let stack = Stack()
  private let home = NavEntry.feed(Subreddit(.home))

  private func model(_ entry: NavEntry, in stack: AnyObject) -> Model {
    entry.state(in: stack).keep { Model() }.model
  }

  @Test func aPostOpenedFromAFeedKeepsTheLoadedPost() {
    let loaded = Post(id: "abc", subreddit: "apple")
    loaded.data = PostData.fixture(id: "abc")
    router.firstSelected = home
    router.open(.post(loaded), from: .feed)
    let entry = router.postColumn[0]
    #expect(entry.route.post.map(entry.post) === loaded)
  }

  @Test func anEntryMadeFromARouteKeepsTheModelItMakes() {
    let ref = PostRef(postID: "abc", subreddit: "apple")
    let entry = NavEntry(.post(ref))
    #expect(entry.post(ref) === entry.post(ref))
    #expect(entry.post(ref).subreddit.feed == .subreddit("apple"))
  }

  @Test func aScreenKeepsItsStateInEveryLayoutOfItsStack() {
    router.firstSelected = home
    router.open(.post(Post(id: "abc", subreddit: "apple")), from: .feed)
    let feed = model(router.fullPath[0], in: stack)
    let post = model(router.compactPath[1].dest, in: stack)
    router.showsPostBesideFeed = true
    #expect(model(router.feedPanePath[0], in: stack) === feed)
    #expect(model(router.postColumn[0], in: stack) === post)
    #expect(feed !== post)
  }

  @Test func theSamePostTwiceInAPathHasTwoStates() {
    let post = Post(id: "abc", subreddit: "apple")
    router.fullPath = [home, .post(post), .user(User(name: "someone")), .post(post)]
    #expect(model(router.fullPath[1], in: stack) !== model(router.fullPath[3], in: stack))
  }

  @Test func choosingTheOpenPostAgainKeepsItsState() {
    router.showsPostBesideFeed = true
    router.firstSelected = home
    router.open(.post(Post(id: "abc", subreddit: "apple")), from: .feed)
    let state = model(router.postColumn[0], in: stack)
    router.open(.post(Post(id: "abc", subreddit: "apple")), from: .feed)
    #expect(model(router.postColumn[0], in: stack) === state)
    router.open(.feed(Subreddit(name: "apple")), from: .feed)
    #expect(model(router.postColumn[0], in: stack) === state)
  }

  @Test func aLoadedPostReplacesTheOneThatNeverLoaded() {
    router.showsPostBesideFeed = true
    router.firstSelected = home
    router.open(NavEntry(.post(PostRef(postID: "abc", subreddit: "apple"))), from: .feed)
    let loaded = Post(id: "abc", subreddit: "apple")
    loaded.data = PostData.fixture(id: "abc")
    router.open(.post(loaded), from: .feed)
    let entry = router.postColumn[0]
    #expect(entry.route.post.map(entry.post) === loaded)
  }

  @Test func aScreenClosedAndOpenedAgainStartsOver() {
    router.firstSelected = home
    router.open(.post(Post(id: "abc", subreddit: "apple")), from: .feed)
    let state = model(router.postColumn[0], in: stack)
    router.goBack()
    router.open(.post(Post(id: "abc", subreddit: "apple")), from: .feed)
    #expect(model(router.postColumn[0], in: stack) !== state)
  }

  @Test func aNewStackForAnotherAccountStartsOver() {
    router.firstSelected = home
    let state = model(home, in: stack)
    #expect(model(home, in: Stack()) !== state)
  }

  @Test func windowsKeepTheirOwnState() throws {
    let other = Router(id: "other")
    let page = try Route.web(#require(URL(string: "https://example.com")))
    router.navigateTo(NavEntry(page))
    other.navigateTo(NavEntry(page))
    #expect(model(router.fullPath[0], in: stack) !== model(other.fullPath[0], in: stack))
  }

  @Test func onlyTheScreenOfAnotherLayoutTakesOver() {
    let first = home.state(in: stack).keep { UserViewSession() }
    #expect(!first.takesOverOnAppear())
    #expect(!first.takesOverOnAppear())
    first.model.selectedSection = .submitted
    let second = home.state(in: stack).keep { UserViewSession() }
    #expect(second.model.selectedSection == .submitted)
    #expect(second.takesOverOnAppear())
    #expect(!second.takesOverOnAppear())
    #expect(!first.takesOverOnAppear())
  }
}

@MainActor
struct NavPlaceTests {
  private let home = NavEntry.feed(Subreddit(.home))
  private let shown = NavEntry.post(Post(id: "abc", subreddit: "apple"))
  private let submitted = NavEntry(.post(PostRef(postID: "new", subreddit: "apple")))
  private let multi = NavEntry(.multiInfo(MultiPath("/user/someone/m/tech/")))

  private func split() -> Nav {
    let nav = Nav()
    nav[.posts].showsPostBesideFeed = true
    nav[.posts].firstSelected = home
    nav.to(shown, from: .posts(.feed))
    return nav
  }

  @Test func aPostSubmittedFromTheFeedReplacesTheShownPost() {
    let nav = split()
    nav.to(submitted, from: .posts(.feed))
    #expect(nav[.posts].fullPath == [home, submitted])
  }

  @Test func theMultiredditEditorOpensInTheFeedColumn() {
    let nav = split()
    nav.to(multi, from: .posts(.feed))
    #expect(nav[.posts].feedPath == [multi])
    #expect(nav[.posts].postColumn == [shown])
  }

  @Test func aScreenOpensInTheTabItWasOpenedFrom() {
    let nav = split()
    nav.activeTab = .inbox
    nav.to(submitted, from: .tab(.inbox))
    #expect(nav[.inbox].fullPath == [submitted])
    #expect(nav[.posts].postColumn == [shown])
    nav.to(submitted, from: .posts(.feed))
    #expect(nav.activeTab == .posts)
  }

  @Test func theFrontPlaceIsTheTabAndColumnOnTop() {
    let nav = split()
    #expect(nav.frontPlace == .posts(.post))
    nav[.posts].closePost()
    #expect(nav.frontPlace == .posts(.feed))
    nav.activeTab = .search
    #expect(nav.frontPlace == .tab(.search))
  }
}
