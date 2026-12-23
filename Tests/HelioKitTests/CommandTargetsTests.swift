import Foundation
import Testing
@testable import HelioKit

struct CommandTargetsTests {
  private func posts(_ ids: [String]) -> [Post] {
    ids.map { Post(id: $0, subreddit: "apple") }
  }

  @Test func nextAndPreviousPostFollowTheFeed() {
    let feed = posts(["a", "b", "c"])
    let open = feed[1].id
    #expect(CommandTargets.post(1, from: open, in: feed)?.id == feed[2].id)
    #expect(CommandTargets.post(-1, from: open, in: feed)?.id == feed[0].id)
  }

  @Test func thereIsNoPostPastTheFeedsEnds() {
    let feed = posts(["a", "b"])
    #expect(CommandTargets.post(-1, from: feed[0].id, in: feed) == nil)
    #expect(CommandTargets.post(1, from: feed[1].id, in: feed) == nil)
  }

  @Test func aPostThatIsNotInTheFeedHasNoNeighbors() {
    let feed = posts(["a", "b"])
    #expect(CommandTargets.post(1, from: Post(id: "z", subreddit: "apple").id, in: feed) == nil)
  }

  @Test func refreshActsOnTheScreenShownLast() {
    let targets = CommandTargets()
    var refreshed: [String] = []
    _ = targets.register(.init(kind: .subs, place: .posts(.feed), refresh: { refreshed.append("subs") }))
    let feed = targets.register(.init(kind: .feed, place: .posts(.feed), refresh: { refreshed.append("feed") }))
    let post = targets.register(.init(kind: .post, place: .posts(.post), refresh: { refreshed.append("post") }))
    targets.refresh(nav: Nav())
    targets.unregister(post)
    targets.refresh(nav: Nav())
    targets.unregister(feed)
    targets.refresh(nav: Nav())
    #expect(refreshed == ["post", "feed", "subs"])
  }

  @Test func refreshIsUnavailableWithNothingToRefresh() {
    let targets = CommandTargets()
    #expect(!targets.canRefresh(nav: Nav()))
    let search = targets.register(.init(kind: .search, place: .tab(.search), focusSearch: {}))
    #expect(!targets.canRefresh(nav: Nav()))
    targets.unregister(search)
    _ = targets.register(.init(kind: .feed, place: .tab(.me), refresh: {}))
    #expect(targets.canRefresh(nav: Nav()))
  }

  @Test func findFocusesTheSearchFieldShownLast() {
    let targets = CommandTargets()
    var focused: [String] = []
    _ = targets.register(.init(kind: .subs, place: .posts(.feed), focusSearch: { focused.append("subs") }))
    let feed = targets.register(.init(kind: .feed, place: .tab(.me), focusSearch: { focused.append("feed") }))
    _ = targets.register(.init(kind: .post, place: .posts(.post), post: Post(id: "a", subreddit: "apple")))
    targets.find(nav: Nav())
    targets.unregister(feed)
    targets.find(nav: Nav())
    #expect(focused == ["feed", "subs"])
    #expect(!targets.takeSearchFocusRequest())
  }

  @Test func theOpenPostIsThePostShownLast() {
    let targets = CommandTargets()
    let first = Post(id: "a", subreddit: "apple")
    let second = Post(id: "b", subreddit: "apple")
    let a = targets.register(.init(kind: .post, place: .posts(.post), post: first))
    _ = targets.register(.init(kind: .feed, place: .tab(.me), refresh: {}))
    #expect(targets.openPost?.post === first)
    let b = targets.register(.init(kind: .post, place: .posts(.post), post: second))
    #expect(targets.openPost?.post === second)
    targets.unregister(b)
    targets.unregister(a)
    #expect(targets.openPost == nil)
  }

  @Test func aLightboxCoversTheScreensLikeAModal() {
    let targets = CommandTargets()
    _ = targets.register(.init(kind: .feed, place: .tab(.me), refresh: {}))
    let reply = targets.register(.init(kind: .modal, place: .posts(.feed)))
    #expect(targets.showsModal)
    #expect(!targets.showsLightbox)
    targets.unregister(reply)
    let lightbox = targets.register(.init(kind: .lightbox, place: .posts(.feed)))
    #expect(targets.showsModal)
    #expect(targets.showsLightbox)
    #expect(!targets.canRefresh(nav: Nav()))
    targets.unregister(lightbox)
    #expect(!targets.showsLightbox)
    #expect(targets.canRefresh(nav: Nav()))
  }
}

struct AdjacentPostTests {
  private let feed = ["a", "b", "c"].map { Post(id: $0, subreddit: "apple") }
  private let home = NavEntry.feed(Subreddit(.home))
  private let profile = NavEntry.user(User(name: "someone"))

  private func router(open: Int, columns: Bool, above: [NavEntry] = []) -> Router {
    let router = Router(id: "test")
    router.firstIsSidebarSelection = columns
    router.showsPostBesideFeed = columns
    router.fullPath = [home, .post(feed[open])] + above
    return router
  }

  @Test func theFeedsPostsStayAvailableWhileItsPostCoversIt() {
    let targets = CommandTargets()
    let registration = targets.register(.init(kind: .feed, place: .posts(.feed), posts: { feed }))
    targets.unregister(registration)
    let router = router(open: 1, columns: false)
    #expect(targets.adjacentPost(1, in: router)?.id == feed[2].id)
    #expect(targets.adjacentPost(-1, in: router)?.id == feed[0].id)
  }

  @Test func onlyAFeedThatShowsScrollsToThePostItOpens() {
    let targets = CommandTargets()
    var reveals = 0
    var target = CommandTargets.Target(kind: .feed, place: .posts(.feed), posts: { feed })
    target.reveal = { _ in reveals += 1 }
    let registration = targets.register(target)
    let router = router(open: 0, columns: true)
    targets.openAdjacentPost(1, in: router)
    #expect(router.postColumn.first?.route.post?.id.bareID == feed[1].id)
    #expect(reveals == 1)
    targets.unregister(registration)
    targets.openAdjacentPost(1, in: router)
    #expect(router.postColumn.first?.route.post?.id.bareID == feed[2].id)
    #expect(reveals == 1)
  }

  @Test func besideTheFeedNextFollowsTheMarkedPostUnderScreensOpenedFromIt() {
    #expect(CommandTargets.feedPostID(in: router(open: 1, columns: true, above: [profile])) == feed[1].id)
  }

  @Test func inOneStackOnlyThePostItselfMoves() {
    #expect(CommandTargets.feedPostID(in: router(open: 1, columns: false)) == feed[1].id)
    #expect(CommandTargets.feedPostID(in: router(open: 1, columns: false, above: [profile])) == nil)
    #expect(CommandTargets.feedPostID(in: router(open: 1, columns: false, above: [.post(feed[2])])) == nil)
  }

  @Test func aProfileAtTheRootIsAFeedToMoveThrough() {
    let router = Router(id: "test")
    router.firstIsSidebarSelection = true
    router.fullPath = [profile, .post(feed[1])]
    #expect(CommandTargets.feedPostID(in: router) == feed[1].id)
  }

  @Test func aPostAtTheRootIsntAFeed() {
    let router = Router(id: "test")
    router.firstIsSidebarSelection = true
    router.fullPath = [.post(feed[0]), .post(feed[1])]
    #expect(CommandTargets.feedPostID(in: router) == nil)
  }

  @Test func aProfileOpenedOverAStandalonePostIsAFeedToMoveThrough() {
    let router = Router(id: "test")
    router.firstIsSidebarSelection = true
    router.fullPath = [.post(feed[0]), profile, .post(feed[1])]
    #expect(CommandTargets.feedPostID(in: router) == feed[1].id)
    router.fullPath = [home, .subredditInfo(Subreddit(name: "apple")), .post(feed[1])]
    #expect(CommandTargets.feedPostID(in: router) == nil)
  }

  @Test func withNoPostOpenThereIsNothingToMoveFrom() {
    let router = Router(id: "test")
    router.fullPath = [home]
    #expect(CommandTargets.feedPostID(in: router) == nil)
  }

  @Test func findNeedsAFieldOrAnAccountForTheSearchTab() {
    let targets = CommandTargets()
    #expect(!targets.canFind(credential: nil))
    let registration = targets.register(.init(kind: .feed, place: .posts(.feed), focusSearch: {}))
    #expect(targets.canFind(credential: nil))
    targets.unregister(registration)
    #expect(!targets.canFind(credential: nil))
  }

  @Test func aDiscardedFeedIsntKeptForNextPost() {
    let targets = CommandTargets()
    let registration = targets.register(.init(kind: .feed, place: .posts(.feed), posts: { feed }))
    targets.unregister(registration)
    targets.forgetPostsFeed(registration)
    #expect(targets.adjacentPost(1, in: router(open: 1, columns: false)) == nil)
    let kept = targets.register(.init(kind: .feed, place: .posts(.feed), posts: { feed }))
    targets.unregister(kept)
    targets.forgetPostsFeed(UUID())
    #expect(targets.adjacentPost(1, in: router(open: 1, columns: false)) == feed[2])
  }

  @Test func nextPastTheLoadedPostsLoadsTheNextPageAndOpensItsFirstPost() async {
    let targets = CommandTargets()
    var loaded = feed
    let more = Post(id: "d", subreddit: "apple")
    let registration = targets.register(.init(kind: .feed, place: .posts(.feed), posts: { loaded }, canLoadMore: { true }, loadMore: { loaded.append(more) }))
    targets.unregister(registration)
    let router = router(open: 2, columns: false)
    #expect(targets.adjacentPost(1, in: router) == nil)
    #expect(targets.canOpenAdjacentPost(1, in: router))
    await targets.openAdjacentPost(1, in: router)?.value
    #expect(router.postColumn.first?.route.post?.id.bareID == more.id)
  }

  @Test func nextKeepsPagingPastPagesWithoutPosts() async {
    let targets = CommandTargets()
    var loaded = feed
    var pages = 0
    let more = Post(id: "d", subreddit: "apple")
    let registration = targets.register(.init(kind: .feed, place: .posts(.feed), posts: { loaded }, canLoadMore: { true }, loadMore: {
      pages += 1
      if pages == 2 {
        loaded.append(more)
      }
    }))
    targets.unregister(registration)
    let router = router(open: 2, columns: false)
    await targets.openAdjacentPost(1, in: router)?.value
    #expect(pages == 2)
    #expect(router.postColumn.first?.route.post?.id.bareID == more.id)
  }

  @Test func nextStopsPagingAfterAFewEmptyPages() async {
    let targets = CommandTargets()
    var pages = 0
    let registration = targets.register(.init(kind: .feed, place: .posts(.feed), posts: { feed }, canLoadMore: { true }, loadMore: { pages += 1 }))
    targets.unregister(registration)
    let router = router(open: 2, columns: false)
    await targets.openAdjacentPost(1, in: router)?.value
    #expect(pages == CommandTargets.maxPagesPerStep)
  }

  @Test func nextStopsAtTheEndOfTheFeed() {
    let targets = CommandTargets()
    _ = targets.register(.init(kind: .feed, place: .posts(.feed), posts: { feed }, canLoadMore: { false }, loadMore: {}))
    let router = router(open: 2, columns: false)
    #expect(!targets.canOpenAdjacentPost(1, in: router))
    #expect(targets.openAdjacentPost(1, in: router) == nil)
    _ = targets.register(.init(kind: .feed, place: .posts(.feed), posts: { feed }, canLoadMore: { true }, loadMore: {}))
    #expect(!targets.canOpenAdjacentPost(-1, in: self.router(open: 0, columns: false)))
  }

  @Test func aPageThatArrivesAfterTheUserMovedOnDoesntOpenAPost() async {
    let targets = CommandTargets()
    var loaded = feed
    let router = router(open: 2, columns: false)
    _ = targets.register(.init(kind: .feed, place: .posts(.feed), posts: { loaded }, canLoadMore: { true }, loadMore: {
      loaded.append(Post(id: "d", subreddit: "apple"))
      router.closePost()
    }))
    await targets.openAdjacentPost(1, in: router)?.value
    #expect(router.postColumn.isEmpty)
  }

  @Test func aReplyStartedWhileThePageLoadsKeepsItsPost() async {
    let targets = CommandTargets()
    var loaded = feed
    _ = targets.register(.init(kind: .feed, place: .posts(.feed), posts: { loaded }, canLoadMore: { true }, loadMore: {
      loaded.append(Post(id: "d", subreddit: "apple"))
      _ = targets.register(.init(kind: .modal, place: .posts(.feed)))
    }))
    let router = router(open: 2, columns: false)
    await targets.openAdjacentPost(1, in: router)?.value
    #expect(router.postColumn.first?.route.post?.id.bareID == feed[2].id)
  }

  @Test func aScreenOpenedOverThePostWhileThePageLoadsStays() async {
    let targets = CommandTargets()
    var loaded = feed
    let router = router(open: 2, columns: true)
    _ = targets.register(.init(kind: .feed, place: .posts(.feed), posts: { loaded }, canLoadMore: { true }, loadMore: {
      loaded.append(Post(id: "d", subreddit: "apple"))
      router.open(profile, from: .post)
    }))
    await targets.openAdjacentPost(1, in: router)?.value
    #expect(router.fullPath == [home, .post(feed[2]), profile])
  }

  @Test func anotherFeedChosenWhileThePageLoadsKeepsThePost() async {
    let targets = CommandTargets()
    var loaded = feed
    _ = targets.register(.init(kind: .feed, place: .posts(.feed), posts: { loaded }, canLoadMore: { true }, loadMore: {
      loaded.append(Post(id: "d", subreddit: "apple"))
      _ = targets.register(.init(kind: .feed, place: .posts(.feed), posts: { loaded }))
    }))
    let router = router(open: 2, columns: true)
    await targets.openAdjacentPost(1, in: router)?.value
    #expect(router.postColumn.first?.route.post?.id.bareID == feed[2].id)
  }

  @Test func aPageThatArrivesAfterLeavingThePostsTabDoesntOpenAPost() async {
    let targets = CommandTargets()
    var loaded = feed
    _ = targets.register(.init(kind: .feed, place: .posts(.feed), posts: { loaded }, canLoadMore: { true }, loadMore: { loaded.append(Post(id: "d", subreddit: "apple")) }))
    let router = router(open: 2, columns: true)
    await targets.openAdjacentPost(1, in: router, stillShown: { false })?.value
    #expect(router.postColumn.first?.route.post?.id.bareID == feed[2].id)
  }

  @Test func feedsOutsideThePostsTabsFeedColumnArentUsed() {
    let targets = CommandTargets()
    _ = targets.register(.init(kind: .feed, place: .posts(.post), posts: { feed }))
    _ = targets.register(.init(kind: .feed, place: .tab(.me), posts: { feed }))
    #expect(targets.adjacentPost(1, in: router(open: 0, columns: true)) == nil)
  }
}

struct ModalTests {
  @Test func aModalSuspendsThePostCommands() {
    let targets = CommandTargets()
    _ = targets.register(.init(kind: .post, place: .posts(.post), post: Post(id: "a", subreddit: "apple")))
    #expect(!targets.showsModal)
    let reply = targets.register(.init(kind: .modal, place: .posts(.feed)))
    #expect(targets.showsModal)
    #expect(targets.isCovered(nav: Nav()))
    #expect(targets.openPost?.post != nil)
    #expect(!targets.canRefresh(nav: Nav()))
    targets.unregister(reply)
    #expect(!targets.showsModal)
  }
}

struct CommandTargetUpdateTests {
  @Test func anUpdatedTargetChangesWhatTheCommandsCanDo() {
    let targets = CommandTargets()
    let search = targets.register(.init(kind: .search, place: .tab(.search), focusSearch: {}))
    #expect(!targets.canRefresh(nav: Nav()))
    targets.update(search, to: .init(kind: .search, place: .tab(.search), refresh: {}, focusSearch: {}))
    #expect(targets.canRefresh(nav: Nav()))
    targets.update(search, to: .init(kind: .search, place: .tab(.search), focusSearch: {}))
    #expect(!targets.canRefresh(nav: Nav()))
  }
}

struct SubsListSelectionTests {
  private let pics = NavEntry.feed(Subreddit(name: "pics"))
  private let apple = NavEntry.feed(Subreddit(name: "apple"))

  @Test func aFavoritesTwoRowsAreDifferentRowsForTheSameFeed() {
    let favorite = Subreddits.RowSelection(dest: pics, inFavorites: true)
    let regular = Subreddits.RowSelection(dest: pics)
    #expect(favorite != regular)
    #expect(favorite.dest == regular.dest)
  }

  @Test func theRowChosenStaysSelected() {
    let favorite = Subreddits.RowSelection(dest: pics, inFavorites: true)
    #expect(Subreddits.RowSelection.row(for: pics, chosen: favorite) == favorite)
  }

  @Test func aSubredditOpenedByNameSelectsItsCachedRow() throws {
    let json = #"{"name": "t5_2qh1f", "id": "2qh1f", "display_name": "Apple", "url": "/r/Apple/", "public_description": ""}"#
    let cached = try NavEntry.feed(Subreddit(data: JSONDecoder().decode(SubredditData.self, from: Data(json.utf8))))
    let row = Subreddits.RowSelection(dest: cached)
    #expect(Subreddits.RowSelection.row(for: apple, chosen: nil) == row)
    #expect(Set([row]).contains(.init(dest: apple)))
    #expect(Subreddits.RowSelection(dest: apple, inFavorites: true) != row)
    let rHome = try NavEntry.feed(Subreddit(data: JSONDecoder().decode(SubredditData.self, from: Data(#"{"name": "t5_2qs0q", "id": "2qs0q", "display_name": "home", "url": "/r/home/", "public_description": ""}"#.utf8))))
    #expect(Subreddits.RowSelection(dest: .feed(Subreddit(.home))) != .init(dest: rHome))
  }

  @Test func aFavoriteRowThatNoLongerShowsFallsBackToTheRegularRow() {
    let favorite = Subreddits.RowSelection(dest: pics, inFavorites: true)
    #expect(Subreddits.RowSelection.row(for: pics, chosen: favorite, favoriteShows: { _ in false }) == .init(dest: pics))
    #expect(Subreddits.RowSelection.row(for: pics, chosen: favorite, favoriteShows: { _ in true }) == favorite)
  }

  @Test func aFeedOpenedElsewhereSelectsItsRegularRow() {
    let favorite = Subreddits.RowSelection(dest: pics, inFavorites: true)
    #expect(Subreddits.RowSelection.row(for: apple, chosen: favorite) == .init(dest: apple))
    #expect(Subreddits.RowSelection.row(for: pics, chosen: nil) == .init(dest: pics))
    #expect(Subreddits.RowSelection.row(for: nil, chosen: favorite) == nil)
  }
}

struct ReplyAvailabilityTests {
  @Test func anOpenPostTakesReplies() {
    #expect(postSampleData.acceptsReplies)
  }

  @Test func anArchivedPostDoesntTakeReplies() {
    var data = postSampleData
    data.archived = true
    #expect(!data.acceptsReplies)
    data.can_mod_post = true
    #expect(!data.acceptsReplies)
  }

  @Test func aLockedPostTakesRepliesOnlyFromItsModerators() {
    var data = postSampleData
    data.locked = true
    #expect(!data.acceptsReplies)
    data.can_mod_post = true
    #expect(data.acceptsReplies)
  }
}
