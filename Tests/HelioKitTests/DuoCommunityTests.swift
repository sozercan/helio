import SwiftUI
import Testing
@testable import HelioKit

@MainActor
struct DuoCommunityTests {
  private let community = Subreddit(name: "example")
  private let post = NavEntry.post(Post(id: "abc", subreddit: "example"))

  @Test func directoryReusesTheFeedAndRespectsPins() throws {
    let router = Router(id: "test")
    router.usesDuoPanes = true
    router.showsPostBesideFeed = true
    router.firstSelected = .feed(community)
    let entry = try #require(router.firstSelected)
    let original = entry.state(in: router)
    #expect(router.canBrowseDirectory)
    router.open(post, from: .feed)
    #expect(!router.canBrowseDirectory)
    #expect(router.feedPanePath == [entry])
    router.closePost()
    #expect(router.canBrowseDirectory)
    #expect(router.firstSelected?.state(in: router) === original)
    router.open(post, from: .feed)
    router.pinsPost = true
    router.feedPanePath = []
    #expect(!router.canBrowseDirectory)
    router.closePost()
    #expect(router.canBrowseDirectory)
  }

  @Test func communitySectionsKeepTheOriginalDiscussionAndSelectedTab() throws {
    let router = Router(id: "test")
    router.usesDuoPanes = true
    router.showsPostBesideFeed = true
    router.fullPath = [.feed(community), post]
    let entry = NavEntry.subredditInfo(community)
    router.open(entry, from: .post)
    let session = entry.state(in: router).keep { CommunitySession() }.model
    session.selectedTab = .wiki
    let wiki = try NavEntry.web(#require(URL(string: "https://www.reddit.com/r/example/wiki/faq")))
    router.open(wiki, from: .post)
    #expect(router.paneRootPath.last == entry)
    #expect(router.paneDetails == [wiki])
    router.paneDetails = []
    let destination = try #require(DuoDestination(entry: entry, stack: router))
    #expect(destination.state.keep { CommunitySession() }.model.selectedTab == .wiki)
    router.paneRootPath.removeLast()
    #expect(router.postColumn == [post])
    #expect(router.paneRootIndex == nil)
  }

  @Test func multiredditMemberSelectionReplacesThePreviousPreview() {
    let router = Router(id: "test")
    router.usesDuoPanes = true
    router.showsPostBesideFeed = true
    let multi = NavEntry(.multiInfo(MultiPath("/user/placeholder/m/examples")))
    router.open(multi, from: .feed)
    router.open(.feed(community), from: .feed)
    router.open(post, from: .post)
    #expect(router.paneRootPath == [multi])
    #expect(router.paneDetails == [.feed(community), post])
    let next = NavEntry.feed(Subreddit(name: "another"))
    router.open(next, from: .feed)
    #expect(router.paneDetails == [next])
    router.open(.subredditInfo(community), from: .post)
    #expect(router.paneRootPath.count == 3)
    router.goBack()
    #expect(router.paneDetails == [next])
  }

  @Test func wikiLinksStayInTheTabThatOpenedTheCommunity() throws {
    let nav = Nav(activeTab: .search)
    let router = nav[.search]
    router.pairedTab = .search
    router.open(.subredditInfo(community), from: .feed)
    try nav.openLink(#require(URL(string: "https://www.reddit.com/r/example/comments/abc/title/")), from: NavPlace(tab: .search, column: .post))
    #expect(nav.activeTab == .search)
    #expect(router.paneDetails == [post])
    #expect(nav[.posts].isAtRoot)
  }

  #if !targetEnvironment(macCatalyst)
    @Test func windowPresentationKeepsOneComposerAcrossFolds() async throws {
      let nav = Nav()
      let metrics = WindowMetrics()
      let frame = CGRect(x: 0, y: 0, width: 840, height: 720)
      let hinge = CGRect(x: 412, y: 0, width: 16, height: 720)
      metrics.update(size: frame.size, contentFrame: frame, divisionFrame: .some(hinge), divisionActive: true)
      let presenter = Color.clear.duoSheet(item: Bindable(nav).presentingSheet, supportsPair: \.supportsDuo) { _ in
        Marker(tag: 703)
      }
      .environment(\.windowMetrics, metrics)
      .transaction { $0.disablesAnimations = true }
      let host = UIHostingController(rootView: presenter)
      let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
      let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: frame)
      window.rootViewController = host
      window.isHidden = false
      defer { window.isHidden = true }
      window.layoutIfNeeded()
      nav.present(.composeMessage("", nil))
      let deadline = ContinuousClock.now + .seconds(8)
      while host.presentedViewController == nil, ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(30))
      }
      let composer = try #require(host.presentedViewController)
      #expect(composer.modalPresentationStyle == .fullScreen || composer.modalPresentationStyle == .overFullScreen)
      metrics.update(divisionFrame: .some(nil), divisionActive: false)
      try await Task.sleep(for: .milliseconds(150))
      #expect(host.presentedViewController === composer)
      #expect(nav.presentingSheet == .composeMessage("", nil))
      nav.present(nil)
      let dismissal = ContinuousClock.now + .seconds(8)
      while host.presentedViewController != nil, !composer.isBeingDismissed, ContinuousClock.now < dismissal {
        try await Task.sleep(for: .milliseconds(30))
      }
      #expect(nav.presentingSheet == nil)
      #expect(host.presentedViewController == nil || composer.isBeingDismissed)
    }

    private struct Marker: UIViewRepresentable {
      let tag: Int
      func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.tag = tag
        return view
      }

      func updateUIView(_ uiView: UIView, context: Context) {}
      func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
      }
    }

    @Test(arguments: [true, false])
    func editorSurvivesMovingBelowThePreviewAndFolding(editorLeading: Bool) async throws {
      let metrics = WindowMetrics()
      let frame = CGRect(x: 0, y: 0, width: 840, height: 720)
      let book = CGRect(x: 376, y: 0, width: 28, height: 720)
      let laptop = CGRect(x: 0, y: 328, width: 840, height: 32)
      metrics.update(size: frame.size, contentFrame: frame, divisionFrame: .some(book), divisionActive: true)
      let composer = DuoComposer(editorLeading: editorLeading) { _ in Marker(tag: 701) } companion: { Marker(tag: 702) }
        .environment(\.windowMetrics, metrics)
      let host = UIHostingController(rootView: composer)
      host.safeAreaRegions = []
      let window = UIWindow(frame: frame)
      window.rootViewController = host
      window.isHidden = false
      defer { window.isHidden = true }
      window.layoutIfNeeded()
      try await Task.sleep(for: .milliseconds(150))
      let editor = try #require(host.view.viewWithTag(701))
      let rect = editor.convert(editor.bounds, to: host.view)
      #expect(editorLeading ? rect.maxX == book.minX : rect.minX == book.maxX)
      metrics.update(divisionFrame: .some(laptop))
      try await Task.sleep(for: .milliseconds(150))
      let preview = try #require(host.view.viewWithTag(702))
      #expect(preview.convert(preview.bounds, to: host.view).maxY == laptop.minY)
      #expect(editor.convert(editor.bounds, to: host.view).minY == laptop.maxY)
      metrics.update(divisionFrame: .some(nil), divisionActive: false)
      try await Task.sleep(for: .milliseconds(150))
      #expect(host.view.viewWithTag(701) === editor)
      #expect(host.view.viewWithTag(702) == nil)
      #expect(editor.bounds.size == frame.size)
    }

    @Test func settingsStacksTheDirectoryAboveTheSelectedPanel() async throws {
      let metrics = WindowMetrics()
      let frame = CGRect(x: 0, y: 0, width: 640, height: 840)
      let hinge = CGRect(x: 0, y: 395, width: frame.width, height: 30)
      metrics.update(size: frame.size, contentFrame: frame, divisionFrame: .some(hinge), divisionActive: true, horizontalSizeClass: .compact)
      let nav = Nav(activeTab: .settings)
      let router = nav[.settings]
      router.fullPath = [.setting(.help)]
      let settings = Settings(router: router).environment(\.nav, nav).environment(\.windowMetrics, metrics).environment(\.useTheme, defaultTheme)
      let host = UIHostingController(rootView: settings)
      host.safeAreaRegions = []
      let window = UIWindow(frame: frame)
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
      #expect(frames.contains { $0.maxY == hinge.minY })
      #expect(frames.contains { $0.minY == hinge.maxY })
      #expect(router.firstIsSidebarSelection)
      metrics.update(divisionFrame: .some(nil), divisionActive: false)
      try await Task.sleep(for: .milliseconds(150))
      #expect(!router.firstIsSidebarSelection)
      #expect(router.fullPath == [.setting(.help)])
    }
  #endif
}
