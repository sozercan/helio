import CoreData
import Defaults
import Foundation
import SwiftUI
import Testing
@testable import HelioKit

struct RouterTests {
  private func feed(_ name: String) -> NavEntry {
    .feed(Subreddit(name: name))
  }

  private let post = NavEntry.post(Post(id: "abc", subreddit: "apple"))
  private let user = NavEntry.user(User(name: "someone"))

  @Test func choosingAnotherFeedReplacesTheWholePath() {
    let router = Router(id: "test")
    router.firstSelected = feed("apple")
    router.navigateTo(post)
    router.navigateTo(user)
    router.firstSelected = feed("pics")
    #expect(router.fullPath == [feed("pics")])
    #expect(router.path.isEmpty)
  }

  @Test func tellsWhetherThePostSitsBesideItsOwnSubredditFeed() {
    let router = Router(id: "test")
    router.firstSelected = feed("apple")
    router.navigateTo(post)
    #expect(!router.feedColumnShowsBeside(subredditNamed: "apple"))
    router.showsPostBesideFeed = true
    #expect(router.feedColumnShowsBeside(subredditNamed: "apple"))
    #expect(!router.feedColumnShowsBeside(subredditNamed: "pics"))
    router.open(user, from: .feed)
    #expect(!router.feedColumnShowsBeside(subredditNamed: "apple"))
  }

  @Test func choosingTheSameFeedKeepsItsScreens() {
    let router = Router(id: "test")
    router.firstSelected = feed("apple")
    router.navigateTo(post)
    router.firstSelected = feed("apple")
    #expect(router.fullPath == [feed("apple"), post])
  }

  @Test func aSubredditKnownByNameIsTheSameFeedAsItsCachedCopy() throws {
    let json = #"{"name": "t5_2qh1f", "id": "2qh1f", "display_name": "Apple", "url": "/r/Apple/", "public_description": ""}"#
    let cached = try Subreddit(data: JSONDecoder().decode(SubredditData.self, from: Data(json.utf8)))
    let router = Router(id: "test")
    router.firstSelected = .feed(cached)
    router.navigateTo(post)
    router.firstSelected = feed("apple")
    #expect(router.fullPath.count == 2)
    #expect(feed("apple") == .feed(cached))
    #expect(feed("pics") != .feed(cached))
  }

  @Test func builtInFeedsDontMatchSubredditsOfTheSameName() throws {
    let json = #"{"name": "t5_2qs0q", "id": "2qs0q", "display_name": "home", "url": "/r/home/", "public_description": ""}"#
    let rHome = try Subreddit(data: JSONDecoder().decode(SubredditData.self, from: Data(json.utf8)))
    #expect(NavEntry.feed(Subreddit(.home)) != .feed(rHome))
    #expect(feed("home") == .feed(rHome))
    #expect(QuickAction.subreddit(for: .home).data == nil)
    let router = Router(id: "test")
    router.firstSelected = .feed(Subreddit(.home))
    router.navigateTo(post)
    router.firstSelected = .feed(rHome)
    #expect(router.path.isEmpty)
    #expect(router.fullPath.first?.route == .feed(.subreddit("home")))
  }

  @Test func theSameFeedTakesTheSubredditsDetails() throws {
    let json = #"{"name": "t5_2qh1f", "id": "2qh1f", "display_name": "Apple", "url": "/r/Apple/", "public_description": ""}"#
    let cached = try NavEntry.feed(Subreddit(data: JSONDecoder().decode(SubredditData.self, from: Data(json.utf8))))
    let router = Router(id: "test")
    router.firstSelected = feed("apple")
    router.navigateTo(post)
    router.firstSelected = cached
    #expect(router.fullPath == [cached, post])
    router.firstSelected = feed("apple")
    #expect(router.fullPath == [cached, post])
  }

  @Test func aFeedOpenedByNameTakesTheDetailsInPlace() throws {
    let json = #"{"name": "t5_2qh1f", "id": "2qh1f", "display_name": "Apple", "url": "/r/Apple/", "public_description": ""}"#
    let cached = try Subreddit(data: JSONDecoder().decode(SubredditData.self, from: Data(json.utf8)))
    let byName = Subreddit(name: "apple")
    let router = Router(id: "test")
    router.firstSelected = .feed(byName)
    let routeBefore = router.fullPath.first?.route
    router.firstSelected = .feed(cached)
    guard let entry = router.fullPath.first, case let .feed(feed) = entry.route else {
      Issue.record("expected a subreddit feed")
      return
    }
    let sub = entry.subreddit(feed)
    #expect(sub === byName)
    #expect(sub.id == cached.id)
    #expect(router.firstSelected == .feed(cached))
    #expect(router.fullPath.first?.route == routeBefore)
  }

  @Test func showingAFeedRootByNameKeepsItsSubreddit() throws {
    let json = #"{"name": "t5_2qh1f", "id": "2qh1f", "display_name": "Apple", "url": "/r/Apple/", "public_description": ""}"#
    let cached = try Subreddit(data: JSONDecoder().decode(SubredditData.self, from: Data(json.utf8)))
    let byName = Subreddit(name: "apple")
    let router = Router(id: "test")
    router.firstSelected = .feed(byName)
    router.navigateTo(post)
    router.showFeedRoot(.feed(cached))
    #expect(router.fullPath.count == 1)
    guard let entry = router.fullPath.first, case let .feed(feed) = entry.route else {
      Issue.record("expected a subreddit feed")
      return
    }
    let sub = entry.subreddit(feed)
    #expect(sub === byName)
    #expect(sub.data?.display_name == "Apple")
  }

  @Test func aFeedKeepsItsSettingsKeyWhicheverDetailsItHolds() throws {
    let coordinator = NSPersistentStoreCoordinator(managedObjectModel: AccountListSyncAuthorizationTests.model)
    try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil)
    let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
    context.persistentStoreCoordinator = coordinator
    let json = #"{"name": "t5_2qh1f", "id": "2qh1f", "display_name": "Apple", "url": "/r/Apple/", "public_description": "", "user_has_favorited": true}"#
    let full = try JSONDecoder().decode(SubredditData.self, from: Data(json.utf8))
    let cached = context.performAndWait { SubredditData(entity: CachedSub(data: full, context: context, credentialID: UUID())) }
    #expect(cached.id == full.id)
    #expect(cached.name == full.name)
    #expect(Subreddit(data: cached).feed.key == "r/apple")
    #expect(Subreddit(data: full).feed.key == "r/apple")
    #expect(Subreddit(name: "apple").feed.key == "r/apple")

    let feed = Subreddit(data: full)
    let router = Router(id: "test")
    router.firstSelected = .feed(feed)
    router.firstSelected = .feed(Subreddit(data: cached))
    #expect(feed.feed.key == "r/apple")
    feed.data = full
    #expect(feed.feed.key == "r/apple")
  }

  @Test func reselectingAFeedKeepsDetailsTheSidebarsCopyLacks() throws {
    let full = #"{"name": "t5_2qh1f", "id": "2qh1f", "display_name": "Apple", "url": "/r/Apple/", "public_description": "Apple news", "description": "All things Apple", "subreddit_type": "restricted", "user_has_favorited": false}"#
    let partial = #"{"name": "t5_2qh1f", "id": "2qh1f", "display_name": "Apple", "url": "/r/Apple/", "public_description": "", "subreddit_type": "public", "user_has_favorited": true}"#
    let feed = try Subreddit(data: JSONDecoder().decode(SubredditData.self, from: Data(full.utf8)))
    let sidebar = try Subreddit(data: JSONDecoder().decode(SubredditData.self, from: Data(partial.utf8)))
    let router = Router(id: "test")
    router.firstSelected = .feed(feed)
    router.navigateTo(post)
    router.firstSelected = .feed(sidebar)
    #expect(feed.data?.description == "All things Apple")
    #expect(feed.data?.public_description == "Apple news")
    #expect(feed.data?.subreddit_type == "restricted")
    #expect(feed.data?.user_has_favorited == true)
    #expect(router.fullPath.count == 2)
  }

  @Test func backClosesAPostOpenedFirstBesideTheSidebar() {
    let router = Router(id: "test")
    router.firstIsSidebarSelection = true
    router.firstSelected = post
    #expect(router.canGoBack)
    router.goBack()
    #expect(router.fullPath.isEmpty)
  }

  @Test func showingTheFeedRootClosesItsScreens() {
    let router = Router(id: "test")
    router.firstSelected = feed("apple")
    router.navigateTo(post)
    router.showFeedRoot(feed("apple"))
    #expect(router.fullPath == [feed("apple")])
  }

  @Test func clearingTheSelectionEmptiesThePath() {
    let router = Router(id: "test")
    router.firstSelected = feed("apple")
    router.navigateTo(post)
    router.firstSelected = nil
    #expect(router.fullPath.isEmpty)
  }

  @Test func backKeepsTheSidebarSelectionInTheSplitLayout() {
    let router = Router(id: "test")
    router.firstIsSidebarSelection = true
    router.firstSelected = feed("apple")
    router.navigateTo(post)
    #expect(router.canGoBack)
    router.goBack()
    #expect(router.fullPath == [feed("apple")])
    #expect(!router.canGoBack)
    router.goBack()
    #expect(router.fullPath == [feed("apple")])
  }

  @Test func backPopsTheFeedWhenCollapsed() {
    let router = Router(id: "test")
    router.firstSelected = feed("apple")
    #expect(router.canGoBack)
    router.goBack()
    #expect(router.fullPath.isEmpty)
    #expect(!router.canGoBack)
  }

  @Test func settingsPreviewDoesNotReplaceTheDirectoryWhenFolding() {
    let router = Router(id: "test")
    router.firstIsSidebarSelection = true
    #expect(router.settingsCategory == .setting(.appearance))
    router.settingsDetailPath = []
    router.firstIsSidebarSelection = false
    #expect(router.fullPath.isEmpty)
  }

  @Test func settingsDetailKeepsItsParentWhenFolding() {
    let router = Router(id: "test")
    router.firstIsSidebarSelection = true
    router.settingsDetailPath = [.setting(.themeGallery)]
    router.firstIsSidebarSelection = false
    #expect(router.fullPath == [.setting(.appearance), .setting(.themeGallery)])
    router.goBack()
    #expect(router.fullPath == [.setting(.appearance)])
    router.firstIsSidebarSelection = true
    router.settingsDetailPath = []
    #expect(router.fullPath == [.setting(.appearance)])
  }

  @Test func settingsSidebarKeepsTheCategoryAndReplacesItOnAccountNavigation() {
    let nav = Nav()
    let router = nav[.settings]
    router.firstIsSidebarSelection = true
    router.firstSelected = .setting(.appearance)
    router.navigateTo(.setting(.themeGallery))
    router.goBack()
    #expect(!router.canGoBack)
    #expect(router.fullPath == [.setting(.appearance)])
    nav.navigateTo(.settings, .setting(.credentials), false)
    #expect(router.fullPath == [.setting(.credentials)])
    router.firstIsSidebarSelection = false
    #expect(router.canGoBack)
  }

  @Test func backPopsEveryScreenOfAPlainStack() {
    let router = Router(id: "test")
    router.navigateTo(.setting(.appearance))
    router.navigateTo(.setting(.themeGallery))
    router.goBack()
    router.goBack()
    #expect(router.fullPath.isEmpty)
  }

  private let otherPost = NavEntry.post(Post(id: "def", subreddit: "apple"))
  private let sub = NavEntry.feed(Subreddit(name: "pics"))

  @Test func aPostFromTheFeedOpensInThePostColumn() {
    let router = Router(id: "test")
    router.firstSelected = feed("apple")
    router.open(post, from: .feed)
    #expect(router.feedPath.isEmpty)
    #expect(router.postColumn == [post])
    #expect(router.postPath.isEmpty)
  }

  @Test func anotherPostFromTheFeedReplacesThePostColumn() {
    let router = Router(id: "test")
    router.showsPostBesideFeed = true
    router.firstSelected = feed("apple")
    router.open(post, from: .feed)
    router.open(user, from: .post)
    router.open(otherPost, from: .feed)
    #expect(router.fullPath == [feed("apple"), otherPost])
  }

  @Test func screensOpenedFromThePostStackInThePostColumn() {
    let router = Router(id: "test")
    router.showsPostBesideFeed = true
    router.firstSelected = feed("apple")
    router.open(post, from: .feed)
    router.open(user, from: .post)
    router.open(otherPost, from: .post)
    #expect(router.feedPath.isEmpty)
    #expect(router.postColumn == [post, user, otherPost])
    #expect(router.postPath == [user, otherPost])
  }

  @Test func aWebPageFromTheFeedOpensInThePostColumnAndOneFromThePostStacksOnIt() throws {
    let page = try NavEntry.web(#require(URL(string: "https://example.com/article")))
    let router = Router(id: "test")
    router.showsPostBesideFeed = true
    router.firstSelected = feed("apple")
    router.open(post, from: .feed)
    router.open(page, from: .feed)
    #expect(router.fullPath == [feed("apple"), page])
    #expect(router.postColumn == [page])

    router.open(post, from: .feed)
    router.open(page, from: .post)
    #expect(router.postColumn == [post, page])
    #expect(router.postPath == [page])
  }

  @Test func aSubredditFromTheFeedStacksOnTheFeedAndKeepsTheOpenPost() {
    let router = Router(id: "test")
    router.showsPostBesideFeed = true
    router.firstSelected = feed("apple")
    router.open(post, from: .feed)
    router.open(sub, from: .feed)
    #expect(router.feedPath == [sub])
    #expect(router.postColumn == [post])
    #expect(router.fullPath == [feed("apple"), sub, post])
  }

  @Test func poppingTheFeedColumnKeepsTheOpenPost() {
    let router = Router(id: "test")
    router.firstSelected = feed("apple")
    router.open(sub, from: .feed)
    router.open(post, from: .feed)
    router.feedPath = []
    #expect(router.fullPath == [feed("apple"), post])
  }

  @Test func poppingThePostColumnKeepsItsRoot() {
    let router = Router(id: "test")
    router.firstSelected = feed("apple")
    router.open(post, from: .feed)
    router.open(user, from: .post)
    router.postPath = []
    #expect(router.fullPath == [feed("apple"), post])
  }

  @Test func closingThePostEmptiesThePostColumnOnly() {
    let router = Router(id: "test")
    router.firstSelected = feed("apple")
    router.open(sub, from: .feed)
    router.open(post, from: .feed)
    router.open(user, from: .post)
    router.closePost()
    #expect(router.fullPath == [feed("apple"), sub])
    #expect(router.postColumnStart == nil)
  }

  @Test func backInTheSplitLayoutClosesThePostThenPopsTheFeedButKeepsIt() {
    let router = Router(id: "test")
    router.firstIsSidebarSelection = true
    router.firstSelected = feed("apple")
    router.open(sub, from: .feed)
    router.open(post, from: .feed)
    router.goBack()
    #expect(router.fullPath == [feed("apple"), sub])
    router.goBack()
    #expect(router.fullPath == [feed("apple")])
    router.goBack()
    #expect(router.fullPath == [feed("apple")])
  }

  @Test func choosingAnotherFeedClosesTheOpenPost() {
    let router = Router(id: "test")
    router.firstSelected = feed("apple")
    router.open(post, from: .feed)
    router.firstSelected = feed("pics")
    #expect(router.postColumn.isEmpty)
  }

  @Test func aPostChosenAsTheFeedIsNotThePostColumn() {
    let router = Router(id: "test")
    router.firstSelected = post
    #expect(router.postColumnStart == nil)
    router.open(otherPost, from: .feed)
    #expect(router.postColumn == [otherPost])
  }

  @Test func theFeedPaneHoldsTheFeedAndItsScreensButNotThePost() {
    let router = Router(id: "test")
    router.firstSelected = feed("apple")
    router.open(sub, from: .feed)
    router.open(post, from: .feed)
    #expect(router.feedPanePath == [feed("apple"), sub])
    router.feedPanePath = [feed("apple")]
    #expect(router.fullPath == [feed("apple"), post])
  }

  @Test func goingBackToTheSubsListInTheFeedPaneClosesThePost() {
    let router = Router(id: "test")
    router.firstSelected = feed("apple")
    router.open(post, from: .feed)
    router.feedPanePath = []
    #expect(router.fullPath.isEmpty)
  }

  @Test func backInTheDuoPanesClosesThePostThenTheFeed() {
    let router = Router(id: "test")
    router.showsPostBesideFeed = true
    router.firstSelected = feed("apple")
    router.open(post, from: .feed)
    router.goBack()
    #expect(router.fullPath == [feed("apple")])
    #expect(router.canGoBack)
    router.goBack()
    #expect(router.fullPath.isEmpty)
  }

  @Test func feedPathIgnoresPushesWithoutAFeed() {
    let router = Router(id: "test")
    router.feedPath = [sub]
    #expect(router.fullPath.isEmpty)
  }

  @Test func compactStackPushesPostOpenedFromPostOnTopInsteadOfReplacing() {
    let router = Router(id: "test")
    router.showsPostBesideFeed = false
    router.firstSelected = feed("apple")
    router.open(post, from: .feed)
    router.open(otherPost, from: .feed)
    #expect(router.fullPath == [feed("apple"), post, otherPost])
    router.goBack()
    #expect(router.fullPath == [feed("apple"), post])
    router.goBack()
    #expect(router.fullPath == [feed("apple")])
  }

  @Test func compactStackPushesSubredditAndWebPageOnTopOfPost() throws {
    let page = try NavEntry.web(#require(URL(string: "https://example.com/article")))
    let router = Router(id: "test")
    router.showsPostBesideFeed = false
    router.firstSelected = feed("apple")
    router.open(post, from: .feed)
    router.open(page, from: .feed)
    #expect(router.fullPath == [feed("apple"), post, page])
    #expect(router.compactPath.map(\.column) == [.feed, .post, .post])
    router.goBack()
    #expect(router.fullPath == [feed("apple"), post])

    router.open(sub, from: .feed)
    #expect(router.fullPath == [feed("apple"), post, sub])
    #expect(router.compactPath.map(\.column) == [.feed, .post, .post])
    router.goBack()
    #expect(router.fullPath == [feed("apple"), post])
  }

  @Test func compactPathClassifiesEqualFeedsByPositionAcrossPostBoundary() {
    let router = Router(id: "test")
    router.showsPostBesideFeed = false
    let apple = feed("apple")
    router.firstSelected = apple
    router.open(post, from: .feed)
    router.open(apple, from: .post)

    #expect(router.compactPath == [
      Router.CompactPathEntry(dest: apple, column: .feed),
      Router.CompactPathEntry(dest: post, column: .post),
      Router.CompactPathEntry(dest: apple, column: .post),
    ])

    router.compactPath.removeLast()
    #expect(router.fullPath == [apple, post])
  }

  @Test @MainActor func contentPopGestureTracksEveryAttachedNavigationControllerIndependently() {
    let holder = ViewControllerHolder()
    let feedRoot = UIViewController()
    let feedNav = UINavigationController(rootViewController: feedRoot)
    let postRoot = UIViewController()
    let postNav = UINavigationController(rootViewController: postRoot)

    holder.attach(feedRoot)
    holder.attach(postRoot)
    holder.setSwipeAnywhereEnabled(true)

    #expect(feedNav.interactiveContentPopGestureRecognizer?.isEnabled == true)
    #expect(postNav.interactiveContentPopGestureRecognizer?.isEnabled == true)

    holder.setSwipeAnywhereEnabled(false)
    #expect(feedNav.interactiveContentPopGestureRecognizer?.isEnabled == false)
    #expect(postNav.interactiveContentPopGestureRecognizer?.isEnabled == false)
  }

  @Test @MainActor func attachWalksUpToEnclosingNavigationControllers() {
    let holder = ViewControllerHolder()
    let leaf = UIViewController()
    let container = UIViewController()
    container.addChild(leaf)
    let nav = UINavigationController(rootViewController: container)

    holder.setSwipeAnywhereEnabled(true)
    holder.attach(leaf)
    #expect(nav.interactiveContentPopGestureRecognizer?.isEnabled == true)
  }

  @Test func swipeActionsSetReportsActiveDirections() {
    let none = PostSwipe.none
    let upvote = PostSwipe.upvote

    let allNone = SwipeActionsSet(id: "none", leftFirst: none, leftSecond: none, rightFirst: none, rightSecond: none)
    #expect(!allNone.hasLeftActions)
    #expect(!allNone.hasRightActions)
    #expect(!allNone.hasAnyActions)
    #expect(SwipeUI<PostSwipe>.clampedDragOffset(translationWidth: 80, initialOffset: 30, actionsSet: allNone) == 0)
    #expect(SwipeUI<PostSwipe>.clampedDragOffset(translationWidth: -80, initialOffset: -30, actionsSet: allNone) == 0)

    let leftOnly = SwipeActionsSet(id: "left", leftFirst: upvote, leftSecond: none, rightFirst: none, rightSecond: none)
    #expect(leftOnly.hasLeftActions)
    #expect(!leftOnly.hasRightActions)
    #expect(leftOnly.hasAnyActions)
    #expect(SwipeUI<PostSwipe>.clampedDragOffset(translationWidth: 80, initialOffset: 30, actionsSet: leftOnly) == 0)
    #expect(SwipeUI<PostSwipe>.clampedDragOffset(translationWidth: -80, initialOffset: -30, actionsSet: leftOnly) == -50)

    let rightOnly = SwipeActionsSet(id: "right", leftFirst: none, leftSecond: none, rightFirst: upvote, rightSecond: none)
    #expect(!rightOnly.hasLeftActions)
    #expect(rightOnly.hasRightActions)
    #expect(rightOnly.hasAnyActions)
    #expect(SwipeUI<PostSwipe>.clampedDragOffset(translationWidth: 80, initialOffset: 30, actionsSet: rightOnly) == 50)
    #expect(SwipeUI<PostSwipe>.clampedDragOffset(translationWidth: -80, initialOffset: -30, actionsSet: rightOnly) == 0)
  }

  @Test @MainActor func reversingAnArmedOneSidedSwipeToZeroClearsActionInsteadOfTriggering() {
    let none = PostSwipe.none
    let upvote = PostSwipe.upvote
    let leftOnly = SwipeActionsSet(id: "left", leftFirst: upvote, leftSecond: none, rightFirst: none, rightSecond: none)
    let post = Post(id: "abc", subreddit: "apple")
    post.data = PostData.fixture(id: "abc")

    let armedOffset = SwipeUI<PostSwipe>.clampedDragOffset(translationWidth: -120, initialOffset: -30, actionsSet: leftOnly)
    #expect(armedOffset == -90)
    #expect(SwipeUI<PostSwipe>.triggeredAction(for: armedOffset, actionsSet: leftOnly, entity: post) == .first(.upvote))

    let reversedOffset = SwipeUI<PostSwipe>.clampedDragOffset(translationWidth: 20, initialOffset: -30, actionsSet: leftOnly)
    #expect(reversedOffset == 0)
    #expect(SwipeUI<PostSwipe>.triggeredAction(for: reversedOffset, actionsSet: leftOnly, entity: post) == .idle)
  }
}

struct SplitLayoutTests {
  private func frame(_ width: CGFloat) -> CGRect {
    CGRect(x: 0, y: 0, width: width, height: 900)
  }

  @Test func compactWidthIsOneStack() {
    #expect(!SplitLayout(sizeClass: .compact, frame: frame(1000), division: nil).showsColumns)
  }

  @Test func aNarrowRegularWindowIsOneStack() {
    let layout = SplitLayout(sizeClass: .regular, frame: frame(SplitLayout.minFeedWidth + SplitLayout.minPostWidth - 1), division: nil)
    #expect(!layout.showsColumns)
    #expect(!layout.fitsSidebar)
  }

  @Test func aWideWindowShowsTheFeedAndThePost() {
    let layout = SplitLayout(sizeClass: .regular, frame: frame(820), division: nil)
    #expect(layout.showsColumns)
    #expect(!layout.fitsSidebar)
    #expect(layout.hingeFeedWidth == nil)
  }

  @Test func aFullScreenIPadShowsTheSidebarToo() {
    #expect(SplitLayout(sizeClass: .regular, frame: frame(1366), division: nil).fitsSidebar)
  }

  @Test func theOpenDuoSplitsAtItsHinge() {
    let hinge = CGRect(x: 330, y: 0, width: 8, height: 900)
    for sizeClass in [UserInterfaceSizeClass.compact, .regular] {
      let layout = SplitLayout(sizeClass: sizeClass, frame: frame(668), division: hinge)
      #expect(layout.showsColumns)
      #expect(layout.hingeFeedWidth == 330)
      #expect(layout.hingeWidth == 8)
      #expect(layout.feedPaneWidth == 334)
    }
  }

  @Test func theOpenDuoKeepsTheFeedPaneToAFeedColumnsWidth() {
    let layout = SplitLayout(sizeClass: .regular, frame: frame(867), division: CGRect(x: 455.5, y: 0, width: 40, height: 669))
    #expect(layout.feedPaneWidth == SplitLayout.idealFeedWidth)
  }

  @Test func theOpenDuoUsesTwoPanesInsteadOfTheSplitView() {
    let layout = SplitLayout(sizeClass: .regular, frame: frame(668), division: CGRect(x: 330, y: 0, width: 8, height: 900))
    #expect(layout.usesPanes)
    #expect(!layout.fitsSidebar)
    #expect(!layout.sidebarBesideFeed)
  }

  @Test func landscapeDuoCanSwitchBetweenPanesAndOneStack() {
    let window = CGRect(x: 0, y: 0, width: 867, height: 669)
    let hinge = CGRect(x: 455.5, y: 0, width: 40, height: 669)
    for sizeClass in [UserInterfaceSizeClass.compact, .regular] {
      let split = SplitLayout(sizeClass: sizeClass, frame: window, division: hinge)
      #expect(split.supportsDuoSingleView)
      #expect(split.usesPanes)
      #expect(split.showsColumns)

      let single = SplitLayout(sizeClass: sizeClass, frame: window, division: hinge, duoSingleView: true)
      #expect(single.supportsDuoSingleView)
      #expect(!single.usesPanes)
      #expect(!single.showsColumns)
      #expect(!single.sidebarBesideFeed)
    }
  }

  @Test func singleViewPreferenceOnlyAppliesAcrossALandscapeDuoHinge() {
    let landscape = CGRect(x: 0, y: 0, width: 1200, height: 800)
    let vertical = CGRect(x: 596, y: 0, width: 8, height: 800)
    let horizontal = CGRect(x: 0, y: 396, width: 1200, height: 8)
    let cases: [(CGRect, CGRect?)] = [(landscape, nil), (landscape, horizontal), (landscape, vertical.offsetBy(dx: 600, dy: 0)), (frame(668), vertical)]
    for (window, division) in cases {
      let normal = SplitLayout(sizeClass: .regular, frame: window, division: division)
      #expect(!normal.supportsDuoSingleView)
      #expect(SplitLayout(sizeClass: .regular, frame: window, division: division, duoSingleView: true) == normal)
    }
  }

  @Test func foldingLikeABookSplitsAtTheHingeEvenInSingleView() {
    let window = CGRect(x: 0, y: 0, width: 867, height: 669)
    let hinge = CGRect(x: 455.5, y: 0, width: 40, height: 669)
    for singleView in [false, true] {
      let layout = SplitLayout(sizeClass: .regular, frame: window, division: hinge, folded: true, duoSingleView: singleView)
      #expect(layout.usesPanes)
      #expect(layout.showsColumns)
      #expect(!layout.supportsDuoSingleView)
      #expect(!layout.stacksPanes)
      #expect(layout.fold == .init(axis: .horizontal, feedLength: 455.5, gap: 40))
    }
  }

  @Test func foldingLikeALaptopStacksThePanesAroundTheHinge() {
    let window = CGRect(x: 0, y: 60, width: 669, height: 780)
    let hinge = CGRect(x: 0, y: 413.5, width: 669, height: 40)
    for sizeClass in [UserInterfaceSizeClass.compact, .regular] {
      let layout = SplitLayout(sizeClass: sizeClass, frame: window, division: hinge, folded: true)
      #expect(layout.usesPanes)
      #expect(layout.showsColumns)
      #expect(layout.stacksPanes)
      #expect(!layout.sidebarBesideFeed)
      #expect(layout.fold == .init(axis: .vertical, feedLength: 353.5, gap: 40))
    }
  }

  @Test func aFoldOutsideTheWindowDoesNotSplitIt() {
    let window = CGRect(x: 0, y: 0, width: 413, height: 669)
    let cases = [CGRect(x: 413, y: 0, width: 40, height: 669), CGRect(x: 0, y: 669, width: 413, height: 40)]
    for division in cases {
      let layout = SplitLayout(sizeClass: .compact, frame: window, division: division, folded: true)
      #expect(layout.fold == nil)
      #expect(!layout.showsColumns)
    }
    #expect(SplitLayout(sizeClass: .compact, frame: window, division: nil, folded: true).fold == nil)
  }

  @Test func wideWindowsKeepTheSplitView() {
    for width in [820.0, 1366] {
      let layout = SplitLayout(sizeClass: .regular, frame: frame(width), division: nil)
      #expect(!layout.usesPanes)
      #expect(layout.sidebarBesideFeed)
    }
    #expect(!SplitLayout(sizeClass: .compact, frame: frame(390), division: nil).usesPanes)
    #expect(!SplitLayout(sizeClass: .regular, frame: frame(668), division: CGRect(x: 0, y: 440, width: 668, height: 8)).usesPanes)
  }

  @Test func aWindowOnOneSideOfTheHingeIsOneStack() {
    let leftWindow = CGRect(x: 0, y: 0, width: 330, height: 900)
    let rightWindow = CGRect(x: 338, y: 0, width: 330, height: 900)
    for hinge in [CGRect(x: 330, y: 0, width: 8, height: 900), CGRect(x: 326, y: 0, width: 16, height: 900)] {
      for window in [leftWindow, rightWindow] {
        let layout = SplitLayout(sizeClass: .compact, frame: window, division: hinge)
        #expect(!layout.usesPanes)
        #expect(!layout.showsColumns)
        #expect(layout.hingeFeedWidth == nil)
      }
    }
  }

  @Test func beforeMeasuringAVerticalHingeMeansPanes() {
    let layout = SplitLayout(sizeClass: .compact, frame: .zero, division: CGRect(x: 330, y: 0, width: 8, height: 900))
    #expect(layout.usesPanes)
    #expect(layout.showsColumns)
    #expect(layout.hingeFeedWidth == nil)
  }

  @Test func aHorizontalHingeDoesNotSizeTheFeed() {
    let hinge = CGRect(x: 0, y: 440, width: 668, height: 8)
    let layout = SplitLayout(sizeClass: .regular, frame: frame(668), division: hinge)
    #expect(layout.hingeFeedWidth == nil)
    #expect(!layout.showsColumns)
  }

  @Test func beforeMeasuringTheSizeClassDecides() {
    #expect(SplitLayout(sizeClass: .regular, frame: .zero, division: nil).showsColumns)
    #expect(!SplitLayout(sizeClass: .compact, frame: .zero, division: nil).showsColumns)
    #expect(!SplitLayout(sizeClass: .regular, frame: .zero, division: nil).measured)
    #expect(SplitLayout(sizeClass: .regular, frame: frame(700), division: nil).measured)
  }
}

struct ReadableWidthTests {
  private func column(_ x: CGFloat, _ width: CGFloat) -> CGRect {
    CGRect(x: x, y: 0, width: width, height: 900)
  }

  @Test func wideColumnsAreCapped() {
    #expect(ReadableWidth.contentWidth(column: column(0, 1200), visibleWidth: 1200, division: nil) == ReadableWidth.max)
    #expect(ReadableWidth.contentWidth(column: column(0, 500), visibleWidth: 500, division: nil) == 500)
  }

  @Test func aColumnAcrossTheOpenDuosHingeUsesItsWholeWidth() {
    let hinge = CGRect(x: 580, y: 0, width: 40, height: 900)
    #expect(ReadableWidth.contentWidth(column: column(0, 1200), visibleWidth: 1200, division: hinge) == 1200)
  }

  @Test func theOpenDuosPanesGetTheirOwnWidth() {
    let hinge = CGRect(x: 455.5, y: 0, width: 40, height: 669)
    let feedPane = column(0, 455.5)
    let postPane = CGRect(x: 495.5, y: 0, width: 455.5, height: 669)
    #expect(ReadableWidth.contentWidth(column: feedPane, visibleWidth: 455.5, division: hinge) == 455.5)
    #expect(ReadableWidth.contentWidth(column: postPane, visibleWidth: 371.5, division: hinge) == 371.5)
    let farHinge = CGRect(x: 1000, y: 0, width: 40, height: 900)
    #expect(ReadableWidth.contentWidth(column: column(0, 1000), visibleWidth: 1000, division: farHinge) == ReadableWidth.max)
  }
}

struct RedditLinkTests {
  @MainActor
  @Test func repeatedFeedLinksKeepTheVisibleFeedAndItsOpenPost() {
    let nav = Nav()
    let router = nav[.posts]
    let all = Subreddit(.all)
    router.firstSelected = .feed(all)
    router.showsPostBesideFeed = true
    nav.openIncoming(.reddit(.subreddit(name: "All")))
    #expect(router.path.isEmpty)
    guard let entry = router.firstSelected, case let .feed(feed) = entry.route else {
      Issue.record("Expected All")
      return
    }
    #expect(entry.subreddit(feed) === all)

    nav.openIncomingFeed(named: "pics")
    nav.openIncomingFeed(named: "Pics")
    let post = NavEntry.post(Post(id: "abc", subreddit: "pics"))
    router.open(post, from: .feed)
    nav.openIncomingFeed(named: "pics")
    #expect(router.feedPath == [.feed(Subreddit(name: "pics"))])
    #expect(router.postColumn == [post])
  }

  @MainActor
  @Test func aLinkToTheHomeCommunityOpensItInsteadOfTheHomeFeed() {
    let nav = Nav()
    let router = nav[.posts]
    router.firstSelected = .feed(Subreddit(.home))
    nav.openIncomingFeed(named: "home")
    #expect(router.fullPath.last?.route == .feed(.subreddit("home")))
    #expect(Feed(named: "home").path(userName: nil) == "/r/home/")
  }

  @MainActor
  @Test func incomingFeedLinkFromAnotherTabReturnsToTheExistingRoot() {
    let nav = Nav(activeTab: .search)
    let router = nav[.posts]
    let popular = NavEntry.feed(Subreddit(.popular))
    router.firstSelected = popular
    router.navigateTo(.user(User(name: "someone")))
    nav.openIncomingFeed(named: "popular")
    #expect(nav.activeTab == .posts)
    #expect(router.fullPath == [popular])
  }

  @MainActor
  @Test func browserPreferenceAppliesOnlyToOutgoingWebLinks() throws {
    let previous = Defaults[.BehaviorDefSettings]
    defer { Defaults[.BehaviorDefSettings] = previous }
    let nav = Nav()
    let article = try #require(URL(string: "https://example.com/article?q=one#section"))
    let subreddit = try #require(URL(string: "https://www.reddit.com/r/example/"))
    let mail = try #require(URL(string: "mailto:test@example.com"))

    Defaults[.BehaviorDefSettings].openLinksInDefaultBrowser = false
    let compact = nav.webLinkTarget(for: article, from: .posts(.feed), source: .link)
    #expect(compact == (Nav.opensWebPagesInApp ? .webPage : .safariView))
    #expect(nav.webLinkTarget(for: subreddit, from: .posts(.feed), source: .contentWarning) == .webPage)
    #expect(nav.webLinkTarget(for: mail, from: .posts(.feed), source: .link) == .system(mail))
    nav[.posts].showsPostBesideFeed = true
    #expect(nav.webLinkTarget(for: article, from: .posts(.feed), source: .link) == .webPage)

    let pane = NavPlace(tab: .search, column: .post)
    nav[.search].pairedTab = .search
    #expect(nav.webLinkTarget(for: article, from: pane, source: .link) == compact)
    nav[.search].fullPath = [.subredditInfo(Subreddit(name: "example"))]
    #expect(nav.webLinkTarget(for: article, from: pane, source: .link) == .webPage)

    Defaults[.BehaviorDefSettings].openLinksInDefaultBrowser = true
    #expect(nav.webLinkTarget(for: article, from: pane, source: .link) == .system(article))
    #expect(nav.webLinkTarget(for: article, from: .posts(.feed), source: .link) == .system(article))
    #expect(nav.webLinkTarget(for: article, from: .posts(.feed), source: .link) == .system(article))
    #expect(nav.webLinkTarget(for: mail, from: .posts(.feed), source: .link) == .system(mail))
    let browserSubreddit = try #require(URL(string: "https://www.reddit.com/r/example/#:~:open-in-browser"))
    #expect(nav.webLinkTarget(for: subreddit, from: .posts(.feed), source: .contentWarning) == .system(browserSubreddit))
    #expect(nav.webLinkTarget(for: article, from: .posts(.feed), source: .incoming) == compact)
    nav.openLink(subreddit, from: .posts(.feed))
    #expect(nav[.posts].fullPath == [.feed(Subreddit(name: "example"))])
  }

  @MainActor
  @Test func browserHandoffUnwrapsRedditRedirectsAndMarksThem() throws {
    let previous = Defaults[.BehaviorDefSettings]
    defer { Defaults[.BehaviorDefSettings] = previous }
    Defaults[.BehaviorDefSettings].openLinksInDefaultBrowser = true
    let nav = Nav()
    let wiki = "https%3A%2F%2Fwww.reddit.com%2Fr%2Fswift%2Fwiki%2Findex%3Fq%3Done%23section"
    let browserWiki = "https://www.reddit.com/r/swift/wiki/index?q=one#section:~:open-in-browser"
    let otherRedirect = "https://www.google.com/url?q=https%3A%2F%2Fexample.com%2F"
    for (link, expected) in [
      ("https://example.com/a%20b?q=x%2By#one", "https://example.com/a%20b?q=x%2By#one"),
      ("http://example.com/article", "http://example.com/article"),
      ("https://www.reddit.com/r/swift/wiki/index?q=one#section", browserWiki),
      ("https://www.google.com/url?q=\(wiki)&sa=U", browserWiki),
      ("https://duckduckgo.com/l/?uddg=\(wiki)", browserWiki),
      (otherRedirect, otherRedirect),
      ("https://reddit.com/wiki/#:~:text=Swift", "https://reddit.com/wiki/#:~:text=Swift&open-in-browser"),
      ("https://notreddit.com/", "https://notreddit.com/"),
    ] {
      let url = try #require(URL(string: link))
      let target = try #require(URL(string: expected))
      #expect(nav.webLinkTarget(for: url, from: .posts(.post), source: .link) == .system(target))
    }
  }

  @Test func commentLinksOpenTheirPostAndWikiLinksDont() throws {
    let comment = try #require(URL(string: "https://old.reddit.com/r/apple/comments/abc123/a_title/def456/"))
    #expect(Nav.linkDestination(for: comment)?.route == .post(PostRef(postID: "abc123", subreddit: "apple", comment: ThingID(.comment, "def456"))))
    let wiki = try #require(URL(string: "https://www.reddit.com/r/apple/wiki/index"))
    #expect(Nav.linkDestination(for: wiki) == nil)
    let listing = try #require(URL(string: "https://www.reddit.com/r/apple/comments/"))
    #expect(Nav.linkDestination(for: listing) == nil)
  }
}

struct LaunchFeedTests {
  private let home = NavEntry.feed(Subreddit(.home))

  @Test func wideLayoutsOpenHomeInsteadOfAnEmptyFeedColumn() {
    #expect(SubredditsStack.launchFeed(defaultFeed: nil, showsColumns: true, current: nil) == home)
  }

  @Test func aStackStillOpensOnTheSubsList() {
    #expect(SubredditsStack.launchFeed(defaultFeed: nil, showsColumns: false, current: nil) == nil)
  }

  @Test func theDefaultLaunchFeedWinsOverHome() {
    let popular = NavEntry.feed(Subreddit(.popular))
    #expect(SubredditsStack.launchFeed(defaultFeed: .popular, showsColumns: true, current: nil) == popular)
    #expect(SubredditsStack.launchFeed(defaultFeed: .popular, showsColumns: false, current: nil) == popular)
  }

  @Test func forYouOpensHomeForAnAccountWithoutAWebSession() {
    let forYou = NavEntry.feed(Subreddit(.forYou))
    #expect(SubredditsStack.launchFeed(defaultFeed: .forYou, showsColumns: false, current: nil) == forYou)
    #expect(SubredditsStack.launchFeed(defaultFeed: .forYou, showsColumns: false, current: nil, forYouAvailable: false) == home)
    #expect(SubredditsStack.supportedFeed(forYou, forYouAvailable: false) == home)
    #expect(SubredditsStack.supportedFeed(forYou, forYouAvailable: true) == forYou)
    #expect(SubredditsStack.supportedFeed(home, forYouAvailable: false) == home)
    #expect(SubredditsStack.supportedFeed(nil, forYouAvailable: false) == nil)
  }

  @Test func aFeedAlreadyChosenStays() {
    let chosen = NavEntry.feed(Subreddit(name: "pics"))
    #expect(SubredditsStack.launchFeed(defaultFeed: nil, showsColumns: true, current: chosen) == nil)
    #expect(SubredditsStack.launchFeed(defaultFeed: .popular, showsColumns: false, current: chosen) == nil)
  }
}

struct OwnProfileNavigationTests {
  private let me = NavEntry.user(User(name: "Placeholder_User"))
  private let someone = NavEntry.user(User(name: "someone"))
  private let post = NavEntry.post(Post(id: "abc", subreddit: "apple"))

  @Test func openingYourOwnProfileInMeReturnsToItsRoot() {
    let nav = Nav(activeTab: .me)
    nav.to(post, from: .tab(.me), signedInUserName: "placeholder_user")
    nav.to(me, from: .tab(.me), signedInUserName: "placeholder_user")
    #expect(nav[.me].fullPath.isEmpty)
    nav.to(someone, from: .tab(.me), signedInUserName: "placeholder_user")
    #expect(nav[.me].fullPath == [someone])
  }

  @Test func aLoadedProfileMatchesByUsernameNotRedditID() throws {
    let data = try JSONDecoder().decode(UserData.self, from: Data(#"{"id":"abc123","name":"Placeholder_User"}"#.utf8))
    let loaded = NavEntry.user(User(data: data))
    #expect(loaded.route.isProfile(of: "placeholder_user"))
    #expect(!loaded.route.isProfile(of: "abc123"))
    let nav = Nav(activeTab: .me)
    nav.to(post, from: .tab(.me), signedInUserName: "placeholder_user")
    nav.to(loaded, from: .tab(.me), signedInUserName: "placeholder_user")
    #expect(nav[.me].fullPath.isEmpty)
  }

  @Test func yourOwnProfileStillOpensOutsideMe() {
    let nav = Nav(activeTab: .posts)
    nav.to(me, from: .posts(.feed), signedInUserName: "placeholder_user")
    #expect(nav[.posts].fullPath == [me])
  }
}
