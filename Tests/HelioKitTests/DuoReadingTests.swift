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
    private struct Marker: UIViewRepresentable {
      let view: UIView
      func makeUIView(context: Context) -> UIView { view }
      func updateUIView(_ uiView: UIView, context: Context) {}
      func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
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

  @Test func modQueueRemainsOnThePrimarySide() {
    let router = Router(id: "test")
    router.pairedTab = .me
    router.open(.modQueue, from: .feed)
    router.open(post, from: .feed)
    router.open(other, from: .feed)
    #expect(router.tabPrimaryPath == [.modQueue])
    #expect(router.tabSelection == other)
    router.tabPrimaryPath = []
    #expect(router.fullPath.isEmpty)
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

  @Test func sameGalleryRetainsCommentsButPagingToAnotherPostNeverSharesThem() {
    let state = ScreenState()
    let first = ThingID(.post, "abc")
    let discussion = ViewerDiscussion(post: first, state: state)
    #expect(discussion.state(for: first) === state)
    state.postPresentation.showSpoiler = true
    #expect(discussion.state(for: ThingID(.post, "def")) !== state)
    #expect(discussion.state(for: first).postPresentation.showSpoiler)
  }

  @Test func zoomStaysOnTheSamePartOfThePhoto() {
    let anchor = ZoomAnchor(viewport: CGRect(x: 400, y: 100, width: 400, height: 600), content: CGSize(width: 800, height: 1200))
    let offset = anchor.offset(viewport: CGSize(width: 800, height: 300), content: CGSize(width: 1600, height: 600))
    #expect(offset == CGPoint(x: 800, y: 50))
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
