import SwiftUI
import Testing
@testable import HelioKit

@MainActor
struct DuoReadingTests {
  private let frame = CGRect(x: 16, y: 60, width: 828, height: 640)
  private let book = CGRect(x: 416, y: 0, width: 28, height: 750)
  private let laptop = CGRect(x: 0, y: 360, width: 900, height: 40)
  private let feed = NavEntry.feed(Subreddit(.home))
  private let post = NavEntry.post(Post(id: "abc", subreddit: "example"))
  private let other = NavEntry.post(Post(id: "def", subreddit: "example"))

  #if !targetEnvironment(macCatalyst)
    @Test func quotationFollowsTheAppTextSizeWhileOpen() async throws {
      func passage(_ size: DynamicTypeSize) -> some View {
        VStack { Quotation(text: "A passage to quote", quote: .constant(nil)) }
          .environment(\.contentTypeSize, size)
      }
      func findPassage(_ view: UIView) -> UITextView? {
        view as? UITextView ?? view.subviews.lazy.compactMap(findPassage).first
      }
      let host = UIHostingController(rootView: passage(.large))
      let window = UIWindow(frame: frame)
      window.rootViewController = host
      window.isHidden = false
      defer { window.isHidden = true }
      window.layoutIfNeeded()
      try await Task.sleep(for: .milliseconds(100))
      let text = try #require(findPassage(host.view))
      let before = try #require(text.font?.pointSize)
      host.rootView = passage(.accessibility1)
      window.layoutIfNeeded()
      try await Task.sleep(for: .milliseconds(100))
      let after = try #require(findPassage(host.view)?.font?.pointSize)
      #expect(after > before)
      #expect(after == ContentTextScale.size(17, dynamicTypeSize: .accessibility1))
    }

    @Test func profileAndActivityUseOppositePanesAndOneFeed() async throws {
      let user = try User(data: JSONDecoder().decode(UserData.self, from: Data(#"{"name":"Placeholder_User","id":"abc","link_karma":12,"comment_karma":34}"#.utf8)))
      let nav = Nav(activeTab: .me)
      let state = ScreenState()
      let profile = DuoDestination(user: user, state: state)
      let session = state.keep { UserViewSession() }.model
      session.selectedSection = .submitted
      let credential = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant")
      let manager = FeedItemsManager(sorting: nil, currentCredential: { credential }, fetchFn: { _, _, _, _, _ in .page([], nil) })
      await manager.reload()
      _ = state.keep { manager }
      let metrics = WindowMetrics()
      let bounds = CGRect(x: 0, y: 0, width: 840, height: 720)
      metrics.update(size: bounds.size, contentFrame: bounds, divisionFrame: .some(book), divisionActive: true)
      let view = DuoTabStack(tab: .me, router: nav[.me], ownProfile: profile) {
        UserView(user: user, isOwnProfile: true, state: state)
      }
      .environment(\.nav, nav)
      .environment(\.navPlace, .tab(.me))
      .environment(\.windowMetrics, metrics)
      .environment(\.useTheme, defaultTheme)
      let host = UIHostingController(rootView: view)
      host.safeAreaRegions = []
      let window = UIWindow(frame: bounds)
      window.rootViewController = host
      window.isHidden = false
      defer { window.isHidden = true }
      window.layoutIfNeeded()
      try await Task.sleep(for: .milliseconds(250))
      func lists(_ view: UIView) -> [CGRect] {
        if view is UICollectionView {
          return [view.convert(view.bounds, to: host.view)]
        }
        return view.subviews.flatMap(lists)
      }
      let frames = lists(host.view)
      #expect(frames.contains { $0.maxX == book.minX })
      #expect(frames.contains { $0.minX == book.maxX })
      #expect(session.refresher.manager === manager)
      metrics.update(divisionFrame: .some(nil), divisionActive: false)
      try await Task.sleep(for: .milliseconds(250))
      #expect(lists(host.view).contains { $0.width == bounds.width })
      #expect(session.refresher.manager === manager)
      #expect(session.selectedSection == .submitted)
    }

    private struct Marker: UIViewRepresentable {
      let view: UIView
      func makeUIView(context: Context) -> UIView {
        view
      }

      func updateUIView(_ uiView: UIView, context: Context) {}
      func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
      }
    }

    @Test func renderedPanesFollowTheFoldAndPreserveTheirPrimaryView() async throws {
      let first = UIView(), second = UIView()
      let metrics = WindowMetrics()
      let bounds = CGRect(x: 0, y: 0, width: 840, height: 720)
      metrics.update(size: bounds.size, contentFrame: bounds, divisionFrame: .some(book), divisionActive: true)
      let pair = DuoPair { _ in Marker(view: first) } second: { _ in Marker(view: second) }
        .environment(\.windowMetrics, metrics)
        .ignoresSafeArea()
      let host = UIHostingController(rootView: pair)
      host.safeAreaRegions = []
      let window = UIWindow(frame: bounds)
      window.rootViewController = host
      window.isHidden = false
      defer { window.isHidden = true }
      window.layoutIfNeeded()
      try await Task.sleep(for: .milliseconds(100))
      try #require(first.window === window && second.window === window)
      #expect(first.convert(first.bounds, to: host.view).maxX == book.minX)
      #expect(second.convert(second.bounds, to: host.view).minX == book.maxX)
      metrics.update(divisionFrame: .some(laptop))
      try await Task.sleep(for: .milliseconds(100))
      window.layoutIfNeeded()
      #expect(first.convert(first.bounds, to: host.view).maxY == laptop.minY)
      #expect(second.convert(second.bounds, to: host.view).minY == laptop.maxY)
      metrics.update(divisionFrame: .some(nil), divisionActive: false)
      try await Task.sleep(for: .milliseconds(100))
      window.layoutIfNeeded()
      #expect(first.bounds.size == bounds.size)
    }
  #endif

  @Test func divisionUsesTheLocalOriginAndOnlySplitsTheIntersectedWindow() {
    let vertical = DuoDivision(frame: frame, division: book, active: false)
    #expect(vertical?.length == 400)
    #expect(vertical?.gap == 28)
    #expect(vertical?.stacked == false)
    let asymmetric = CGRect(x: 380, y: 0, width: 28, height: 750)
    let rtl = DuoDivision(frame: frame, division: asymmetric, active: true, direction: .rightToLeft)
    #expect(rtl?.length == frame.maxX - asymmetric.maxX)
    let horizontal = DuoDivision(frame: frame, division: laptop, active: true)
    #expect(horizontal?.length == 300)
    #expect(horizontal?.gap == 40)
    #expect(horizontal?.stacked == true)
    #expect(DuoDivision(frame: frame, division: laptop, active: false) == nil)
    let oneSide = CGRect(x: book.maxX, y: 60, width: 400, height: 640)
    #expect(DuoPosture.resolve(frame: oneSide, division: book, active: true, verticalBar: true) == nil)
    #expect(DuoPosture.resolve(frame: oneSide, division: nil, active: false, verticalBar: true) == .folded)
    #expect(DuoPosture.resolve(frame: oneSide, division: nil, active: false, verticalBar: false) == nil)
  }

  @Test func layoutOverridesRoundTripAndRespectUnavailableLayouts() throws {
    var settings = try JSONDecoder().decode(SubredditFeedDefSettings.self, from: Data("{}".utf8))
    settings.layouts[.home] = .compact
    settings.duoLayouts["book"] = .canvas
    settings.setLayout(.compact, for: .saved, posture: .book)
    #expect(settings.duoLayouts["book"] == .canvas)
    let saved = try JSONDecoder().decode(SubredditFeedDefSettings.self, from: JSONEncoder().encode(settings))
    #expect(saved.layout(for: .feed(.home), compactByDefault: false, posture: .book) == .canvas)
    #expect(saved.layout(for: .feed(.home), compactByDefault: false, posture: .flat) == .compact)
    #expect(saved.layout(for: .feed(.saved), compactByDefault: false, posture: .book) == .compact)
    #expect(saved.layout(for: .standard, compactByDefault: true, posture: .book) == .compact)
  }

  @Test func pairedResultsReplaceTheSelectionButLinksPushInsideIt() {
    for tab in [Nav.TabIdentifier.search, .inbox] {
      let router = Router(id: "test")
      router.pairedTab = tab
      router.open(post, from: .feed)
      router.open(feed, from: .post)
      #expect(router.tabSelection == post)
      #expect(router.tabDetailPath == [feed])
      router.open(other, from: .feed)
      #expect(router.fullPath == [other])
      #expect(router.tabPrimaryPath.isEmpty)
      router.pairedTab = nil
      router.open(post, from: .feed)
      #expect(router.fullPath == [other, post])
    }
  }

  @Test func communityOpenedFromMyActivityStaysBesideTheProfile() {
    let router = Router(id: "test")
    router.pairedTab = .me
    let community = NavEntry.feed(Subreddit(name: "example"))
    router.open(community, from: .post)
    router.open(post, from: .post)
    #expect(router.tabPrimaryPath.isEmpty)
    #expect(router.paneDetails == [community, post])
    router.open(.friends, from: .feed)
    #expect(router.tabPrimaryPath == [.friends])
  }

  @Test func modQueueRemainsOnThePrimarySide() {
    let router = Router(id: "test")
    router.pairedTab = .me
    router.open(.modQueue, from: .feed)
    router.open(feed, from: .feed)
    #expect(router.tabPrimaryPath == [.modQueue])
    #expect(router.tabSelection == feed)
    router.open(post, from: .feed)
    router.open(other, from: .feed)
    #expect(router.tabPrimaryPath == [.modQueue])
    #expect(router.tabSelection == other)
    router.tabPrimaryPath = []
    #expect(router.fullPath.isEmpty)
  }

  @Test func openingAProfileFromEitherPaneKeepsTheOriginalDiscussionForBack() throws {
    let profile = NavEntry.user(User(name: "Placeholder_User"))
    for column in [Router.Column.feed, .post] {
      let router = Router(id: "test")
      router.usesDuoPanes = true
      router.showsPostBesideFeed = true
      router.fullPath = [feed, post]
      let discussion = post.state(in: router)
      router.open(profile, from: column)
      #expect(router.paneRootPath == [feed, post, profile])
      #expect(router.paneDetails.isEmpty)
      router.open(other, from: .post)
      #expect(router.paneDetails == [other])
      router.paneDetails = []
      #expect(router.fullPath.last == profile)
      router.paneRootPath.removeLast()
      #expect(router.feedPanePath == [feed])
      let restored = try #require(router.postColumn.first)
      #expect(restored.state(in: router) === discussion)
    }
  }

  @Test func pairedProfileSelectionSurvivesNestedProfilesAndFolding() throws {
    let router = Router(id: "test")
    router.pairedTab = .search
    let entry = NavEntry.user(User(name: "Placeholder_User"))
    let nested = NavEntry.user(User(name: "Other_Placeholder"))
    router.open(entry, from: .feed)
    let details = entry.state(in: router).keep { UserViewSession() }.model
    details.selectedSection = .comments
    let profile = try #require(DuoDestination(entry: entry, stack: router))
    #expect(profile.state.keep { UserViewSession() }.model === details)
    router.open(post, from: .post)
    router.open(nested, from: .post)
    #expect(router.tabPrimaryPath == [entry, post, nested])
    #expect(router.paneDetails.isEmpty)
    router.tabPrimaryPath.removeLast()
    #expect(router.tabPrimaryPath == [entry])
    #expect(router.paneDetails == [post])
    router.pairedTab = nil
    #expect(router.fullPath == [entry, post])
    #expect(router.fullPath.first?.state(in: router).keep { UserViewSession() }.model.selectedSection == .comments)
  }

  @Test func pinnedPostSurvivesFeedChangesAndCanBeReturnedTo() {
    let router = Router(id: "test")
    router.showsPostBesideFeed = true
    router.fullPath = [feed, post]
    router.pinsPost = true
    router.feedPanePath = []
    #expect(router.postColumn == [post])
    router.firstSelected = .feed(Subreddit(.popular))
    router.open(other, from: .feed)
    #expect(router.postColumn == [post, other])
    router.goBack()
    #expect(router.postColumn == [post])
    router.closePost()
    #expect(!router.pinsPost)
    #expect(router.postColumn.isEmpty)
  }

  @Test(arguments: [true, false])
  func showingThePostBesideItsCommentsKeepsTheFeedAndPostOpen(browsesDirectory: Bool) {
    let router = Router(id: "test")
    router.usesDuoPanes = true
    router.showsPostBesideFeed = true
    router.fullPath = [feed, post]
    router.feedPaneChanged(to: [], showsSource: true, browsesDirectory: browsesDirectory)
    #expect(router.feedPanePath == [feed])
    #expect(router.postColumn == [post])
    router.feedPaneChanged(to: [], showsSource: false, browsesDirectory: browsesDirectory)
    #expect(router.postColumn.isEmpty)
    #expect(router.feedPanePath == (browsesDirectory ? [feed] : []))
  }

  @Test func backKeepsThePinBesideCommunitiesUntilTheLastPop() {
    let router = Router(id: "test")
    router.usesDuoPanes = true
    router.showsPostBesideFeed = true
    router.fullPath = [feed, post]
    router.pinsPost = true
    let state = post.state(in: router)
    router.feedPanePath = []
    router.open(other, from: .post)
    router.goBack()
    #expect(router.feedPanePath.isEmpty)
    #expect(router.postColumn == [post])
    #expect(router.pinsPost)
    #expect(router.postColumn.first?.state(in: router) === state)
    router.open(other, from: .post)
    router.compactPath.removeLast()
    #expect(router.compactPath.map(\.column) == [.post])
    #expect(router.pinsPost)
    router.goBack()
    #expect(router.postColumn.isEmpty)
    #expect(!router.pinsPost)
    #expect(!router.canGoBack)
  }

  @Test func foldingIntoTheActiveFeedRestoresTheSameThreadWhenReopened() throws {
    let router = Router(id: "test")
    let open = SplitLayout(sizeClass: .regular, frame: frame, division: book)
    let folded = SplitLayout(sizeClass: .compact, frame: frame, division: nil)
    router.fullPath = [feed, post]
    let state = post.state(in: router)
    router.activePane = .feed
    router.transitionPanes(from: open, to: folded)
    #expect(router.compactPath.map(\.dest) == [feed])
    router.transitionPanes(from: folded, to: open)
    let restored = try #require(router.postColumn.first)
    #expect(restored.state(in: router) === state)
    router.activePane = .post
    router.transitionPanes(from: open, to: folded)
    #expect(router.fullPath == [feed, post])
  }

  @Test func permalinkScopeFollowsTheDiscussionIntoTheViewerUntilExpanded() {
    let state = ScreenState()
    let post = Post(id: "abc", subreddit: "example")
    let comment = ThingID(.comment, "xyz")
    let original = PostView(post: post, subreddit: post.subreddit, highlightID: comment, state: state)
    let discussion = ViewerDiscussion(post: post.identity, state: state)
    let mediaState = discussion.state(for: post.identity)
    let viewer = PostView(post: post, subreddit: post.subreddit, state: mediaState)
    #expect(viewer.highlightID == comment)
    let other = Post(id: "def", subreddit: "example")
    let neighbor = PostView(post: other, subreddit: other.subreddit, state: discussion.state(for: other.identity))
    #expect(neighbor.highlightID == nil)
    let session = mediaState.keep { PostSession(account: nil, sort: .confidence) }.model
    session.highlightID = nil
    #expect(original.highlightID == nil)
    #expect(viewer.highlightID == nil)
    let restored = PostView(post: post, subreddit: post.subreddit, highlightID: comment, state: state)
    #expect(restored.highlightID == nil)
  }

  @Test func sameGalleryRetainsCommentsButPagingToAnotherPostNeverSharesThem() {
    let state = ScreenState()
    let first = ThingID(.post, "abc")
    let discussion = ViewerDiscussion(post: first, state: state)
    #expect(discussion.state(for: first) === state)
    state.postPresentation.showSpoiler = true
    #expect(discussion.state(for: ThingID(.post, "def")) !== state)
    #expect(discussion.state(for: first).postPresentation.showSpoiler)
  }

  @Test func zoomKeepsTheCanvasAnchorWithoutImageDimensions() {
    let anchor = ZoomAnchor(viewport: CGRect(x: 400, y: 100, width: 400, height: 600), content: CGSize(width: 800, height: 1200))
    let offset = anchor.offset(viewport: CGSize(width: 800, height: 300), content: CGSize(width: 1600, height: 600))
    #expect(offset == CGPoint(x: 800, y: 50))
  }

  @Test func zoomFollowsThePhotoWhenLetterboxingChangesSides() {
    let portrait = CGRect(x: 400, y: 100, width: 400, height: 600)
    let landscape = CGRect(x: 550, y: 0, width: 800, height: 300)
    let tallCanvas = CGSize(width: 800, height: 1200)
    let wideCanvas = CGSize(width: 1600, height: 600)
    let anchor = ZoomAnchor(viewport: portrait, content: tallCanvas, imageSize: .square)
    #expect(anchor.center == CGPoint(x: 0.75, y: 0.25))
    #expect(anchor.offset(viewport: landscape.size, content: wideCanvas) == landscape.origin)
    let reversed = ZoomAnchor(viewport: landscape, content: wideCanvas, imageSize: .square)
    #expect(reversed.offset(viewport: portrait.size, content: tallCanvas) == portrait.origin)
  }

  @Test func quoteReplacesSelectedCharactersAndLeavesTheCursorOutsideTheQuote() {
    let result = MDEditor.insertingQuote("one\ntwo", into: "👋 replace end", selection: 2 ..< 9)
    #expect(result.text == "👋 \n> one\n> two\n\n end")
    #expect(result.text.dropFirst(result.cursor) == " end")
  }

  @Test(arguments: ["before >!secret!< after", "before &gt;!secret!&lt; after", "before >!secret!&lt; after"])
  func conversationAndQuoteKeepInlineSpoilersHidden(source: String) {
    #expect(RedditMarkdown(source).quotationText == "before ■ after")
  }

  @Test(arguments: ["---", "**literal**", "1. example", "# heading", "[label](example)", "&lt; &gt; &Hat;", ">!literal!<"])
  func quotingRenderedTextPreservesLiteralMarkdown(source: String) {
    let inserted = MDEditor.insertingQuote(source, into: "", selection: 0 ..< 0)
    #expect(RedditMarkdown(inserted.text).quotationText == source)
  }

  @Test func quotedIndentationDoesNotIntroduceCodeBlocks() {
    let result = MDEditor.insertingQuote("intro\n\n    *literal*", into: "", selection: 0 ..< 0)
    #expect(RedditMarkdown(result.text).quotationText.hasSuffix("    *literal*"))
  }
}
