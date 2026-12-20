import Defaults
import SwiftUI

struct SubredditsStack: View {
  @State var router: Router
  @Default(.BehaviorDefSettings) private var behaviorDefSettings
  @Default(.GeneralDefSettings) private var generalDefSettings
  @State private var columnVisibility: NavigationSplitViewVisibility = .all
  @Environment(\.useTheme) private var selectedTheme
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(\.windowMetrics) private var windowMetrics
  private final class FrameBox {
    var frame: CGRect = .zero
  }

  @State private var layout = SplitLayout(sizeClass: nil, frame: .zero, division: nil)
  @State private var panesWidth: CGFloat = 0
  @State private var lastFrame = FrameBox()

  init(router: Router) {
    self._router = .init(initialValue: router)
  }

  @State private var loaded = false
  @State private var layoutSwitch = LayoutSwitch()
  @AppStorage(DuoSplitDividerGeometry.defaultShareKey) private var savedDuoFeedShare: Double = 0

  var body: some View {
    let currentLayout = layout
    let _ = layoutSwitch.show(layout: currentLayout)
    Group {
      if currentLayout.usesPanes {
        panes(currentLayout)
      } else if currentLayout.showsColumns {
        splitView(currentLayout)
      } else {
        compactStack
      }
    }
    .environment(\.screenStateScope, layoutSwitch)
    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { newFrame in
      lastFrame.frame = newFrame
      updateLayout(for: newFrame, sizeClass: horizontalSizeClass, division: windowMetrics.divisionFrame)
      chooseLaunchFeed(in: newFrame)
    }
    .onChange(of: horizontalSizeClass) { _, newSizeClass in
      if lastFrame.frame.width > 0 {
        updateLayout(for: lastFrame.frame, sizeClass: newSizeClass, division: windowMetrics.divisionFrame)
      }
    }
    .onChange(of: windowMetrics.divisionFrame) { _, newDivision in
      if lastFrame.frame.width > 0 {
        updateLayout(for: lastFrame.frame, sizeClass: horizontalSizeClass, division: newDivision)
      }
    }
    .onChange(of: currentLayout.showsColumns, initial: true) { _, showsColumns in
      router.showsPostBesideFeed = showsColumns
    }
    .onChange(of: currentLayout.sidebarBesideFeed, initial: true) { _, besideFeed in
      router.firstIsSidebarSelection = besideFeed
    }
    .onChange(of: currentLayout.fitsSidebar, initial: true) { _, fits in
      columnVisibility = fits ? .all : .doubleColumn
    }
    .onChange(of: RedditAPI.supportsForYou(RedditCredentialsManager.shared.selectedCredential)) { _, available in
      let supported = Self.supportedFeed(router.firstSelected, forYouAvailable: available)
      if supported != router.firstSelected {
        router.firstSelected = supported
      }
    }
  }

  private func updateLayout(for frame: CGRect, sizeClass: UserInterfaceSizeClass?, division: CGRect?) {
    let next = SplitLayout(sizeClass: sizeClass, frame: frame, division: division)
    if next != layout {
      layout = next
    }
    if next.usesPanes, panesWidth != frame.width {
      panesWidth = frame.width
    }
  }

  @MainActor
  private final class LayoutSwitch {
    private enum Mode: Equatable { case compact, splitView, panes }
    private var mode: Mode?

    func show(layout: SplitLayout) {
      let next: Mode = layout.usesPanes ? .panes : layout.showsColumns ? .splitView : .compact
      if let shown = self.mode, shown != next {
        ScreenStates.shared.beginHandoff(in: self)
      }
      self.mode = next
    }
  }

  private var compactStack: some View {
    NavigationStack(path: $router.compactPath) {
      subsList(inSidebar: false)
        .navigationDestination(for: Router.CompactPathEntry.self) { entry in
          RouterDestinationView(dest: entry.dest, tabID: .posts)
            .environment(\.navColumn, entry.column)
        }
    }
    .environment(\.navColumn, .feed)
    .columnContentWidth()
  }

  private func splitView(_ layout: SplitLayout) -> some View {
    NavigationSplitView(columnVisibility: $columnVisibility) {
      subsList(inSidebar: true)
    } content: {
      NavigationStack(path: $router.feedPath) {
        feedRoot
          .readableWidth()
          .injectInTabDestinations(column: .feed)
          .hidesSidebarToggleOnMac()
      }
      .environment(\.navColumn, .feed)
      .columnContentWidth()
      .navigationSplitViewColumnWidth(min: SplitLayout.minFeedWidth, ideal: SplitLayout.idealFeedWidth, max: SplitLayout.maxFeedWidth)
    } detail: {
      postColumn(layout)
    }
    .navigationSplitViewStyle(.balanced)
    .environment(\.horizontalSizeClass, .regular)
  }

  private static let panesCoordinateSpace = "duo-split-panes"

  private func panes(_ layout: SplitLayout) -> some View {
    let totalWidth = panesWidth
    let share: CGFloat? = savedDuoFeedShare > 0 ? CGFloat(savedDuoFeedShare) : nil
    let settledFeedWidth = DuoSplitDividerGeometry.resolvedFeedWidth(
      savedShare: share,
      totalWidth: totalWidth,
      defaultWidth: layout.feedPaneWidth,
    )
    let canResize = DuoSplitDividerGeometry.canResize(totalWidth: totalWidth)
    let fallbackBase = DuoSplitDividerGeometry.availablePaneWidth(totalWidth: totalWidth) / 2
    let baseWidth = settledFeedWidth ?? fallbackBase
    return HStack(spacing: 0) {
      feedPane
        .environment(\.paneHingeEdges, .trailing)
        .frame(width: settledFeedWidth)
      if canResize {
        DuoSplitPaneDivider(
          baseWidth: baseWidth,
          totalWidth: totalWidth,
          coordinateSpaceName: Self.panesCoordinateSpace,
          savedShare: $savedDuoFeedShare,
        )
        .zIndex(1)
      } else {
        Divider()
      }
      postColumn(layout)
        .environment(\.paneHingeEdges, .leading)
        .environment(\.horizontalSizeClass, .compact)
    }
    .coordinateSpace(name: Self.panesCoordinateSpace)
  }

  private var feedPane: some View {
    NavigationStack(path: $router.feedPanePath) {
      subsList(inSidebar: false)
        .ignoresPaneHingeInsets()
        .injectInTabDestinations()
    }
    .environment(\.navColumn, .feed)
    .columnContentWidth()
    .environment(\.horizontalSizeClass, .compact)
  }

  @ViewBuilder
  private func subsList(inSidebar: Bool) -> some View {
    if let redditCredentialSelectedID = generalDefSettings.redditCredentialSelectedID {
      Subreddits(firstDestination: sidebarSelection(inSidebar: inSidebar), loaded: loaded, currentCredentialID: redditCredentialSelectedID, inSidebar: inSidebar)
        .id("subreddits-list-\(redditCredentialSelectedID)")
        .attachViewControllerToRouter(tabID: .posts)
        .environment(\.navColumn, .feed)
        .hidesSidebarToggleOnMac()
    }
  }

  private func postColumn(_ layout: SplitLayout) -> some View {
    NavigationStack(path: $router.postPath) {
      Group {
        if let post = router.postColumn.first {
          RouterDestinationView(dest: post)
            .id(post)
            .hidesNavigationBarOnMac(layout.showsColumns)
            .closesWebPage(post, router: router)
        } else {
          ContentUnavailableView("No Post Selected", systemImage: "doc.text.image", description: Text("Choose a post from the feed."))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .themedListBG(selectedTheme.posts.bg)
        }
      }
      .ignoresPaneHingeInsets()
      .attachViewControllerToRouter(tabID: .posts)
      .injectInTabDestinations(column: .post)
    }
    .environment(\.navColumn, .post)
    .columnContentWidth()
  }

  private func chooseLaunchFeed(in frame: CGRect) {
    let layout = SplitLayout(sizeClass: horizontalSizeClass, frame: frame, division: windowMetrics.divisionFrame)
    guard !loaded, layout.measured else { return }
    let savedSnapshot: ReadingSessionSnapshot? = if behaviorDefSettings.restoreReadingSession,
                                                    let accountID = generalDefSettings.redditCredentialSelectedID
    {
      ReadingSessionStore.load(accountID: accountID)
    } else {
      nil
    }
    let restoredDestination: Router.NavDest? = if let savedSnapshot {
      ReadingSessionStore.destination(forSavedFeedName: savedSnapshot.feedName, accountID: savedSnapshot.accountID)
    } else {
      nil
    }
    if router.firstSelected == nil, let restoredDestination {
      router.firstSelected = Self.supportedFeed(restoredDestination, forYouAvailable: RedditAPI.supportsForYou(RedditCredentialsManager.shared.selectedCredential))
      if let openPost = savedSnapshot?.openPost,
         let postDestination = ReadingSessionStore.postDestination(for: openPost)
      {
        router.fullPath.append(postDestination)
      }
    } else if let feed = Self.launchFeed(defaultFeed: behaviorDefSettings.preferenceDefaultFeed, showsColumns: layout.showsColumns, current: router.firstSelected, forYouAvailable: RedditAPI.supportsForYou(RedditCredentialsManager.shared.selectedCredential)) {
      router.firstSelected = feed
    }
    withAnimation {
      loaded = true
    }
  }

  static func launchFeed(defaultFeed: String, showsColumns: Bool, current: Router.NavDest?, forYouAvailable: Bool = true) -> Router.NavDest? {
    guard current == nil else { return nil }
    if defaultFeed != "subList" {
      return supportedFeed(.reddit(.subFeed(QuickAction.subreddit(named: defaultFeed))), forYouAvailable: forYouAvailable)
    }
    return showsColumns ? .reddit(.subFeed(Subreddit(id: "home"))) : nil
  }

  static func supportedFeed(_ dest: Router.NavDest?, forYouAvailable: Bool) -> Router.NavDest? {
    if !forYouAvailable, case let .reddit(.subFeed(sub)) = dest, sub.id == forYouKeyword {
      return .reddit(.subFeed(Subreddit(id: "home")))
    }
    return dest
  }

  private func sidebarSelection(inSidebar: Bool) -> Binding<Router.NavDest?> {
    Binding {
      router.firstSelected
    } set: { dest in
      if dest != nil || !inSidebar {
        router.firstSelected = dest
      }
    }
  }

  @ViewBuilder
  private var feedRoot: some View {
    if let firstSelected = router.firstSelected {
      switch firstSelected {
      case let .reddit(.multiFeed(multi)):
        MultiPostsView(multi: multi)
          .id("\(multi.id)-multi-first-tab")
          .attachViewControllerToRouter(tabID: .posts)
      case let .reddit(.subFeed(sub)):
        SubredditPosts(subreddit: sub)
          .id("\(Router.NavDest.reddit(.subFeed(sub)).subredditFeedName ?? sub.id)-sub-first-tab")
          .attachViewControllerToRouter(tabID: .posts)
      case let .reddit(.post(post)):
        if let sub = post.helioData?.subreddit {
          PostView(post: post, subreddit: sub)
            .id("\(post.id)-post-first-tab")
            .attachViewControllerToRouter(tabID: .posts)
        }
      case let .reddit(.postHighlighted(post, highlightID)):
        if let sub = post.helioData?.subreddit {
          PostView(post: post, subreddit: sub, highlightID: highlightID)
            .id("\(post.id)-\(highlightID)-post-first-tab")
            .attachViewControllerToRouter(tabID: .posts)
        }
      case let .reddit(.user(user)):
        UserView(user: user)
          .id("\(user.id)-user-first-tab")
          .attachViewControllerToRouter(tabID: .posts)
      case let .web(url):
        WebPageScreen(url: url)
          .id("\(url.absoluteString)-web-first-tab")
          .attachViewControllerToRouter(tabID: .posts)
      default:
        EmptyView()
      }
    } else {
      ContentUnavailableView("No Feed Selected", systemImage: "rectangle.stack", description: Text("Pick a feed or subreddit."))
        .attachViewControllerToRouter(tabID: .posts)
    }
  }
}

struct SplitLayout: Equatable {
  static let minFeedWidth: CGFloat = 320
  static let idealFeedWidth: CGFloat = 400
  static let maxFeedWidth: CGFloat = 480
  static let minPostWidth: CGFloat = 440
  static let sidebarWidth: CGFloat = 320

  let showsColumns: Bool
  let usesPanes: Bool
  let fitsSidebar: Bool
  let measured: Bool
  let hingeFeedWidth: CGFloat?
  let hingeWidth: CGFloat

  var feedPaneWidth: CGFloat? {
    hingeFeedWidth.map { min($0 + hingeWidth / 2, Self.idealFeedWidth) }
  }

  var sidebarBesideFeed: Bool {
    showsColumns && !usesPanes
  }

  init(sizeClass: UserInterfaceSizeClass?, frame: CGRect, division: CGRect?) {
    let width = frame.width
    let measured = width > 0
    self.measured = measured
    let division = division.flatMap { $0.height > $0.width ? $0 : nil }
    let hinge = division.flatMap { measured && $0.minX > frame.minX && $0.maxX < frame.maxX ? $0 : nil }
    usesPanes = measured ? hinge != nil : division != nil
    showsColumns = usesPanes || (sizeClass != .compact && (!measured || width >= Self.minFeedWidth + Self.minPostWidth))
    fitsSidebar = showsColumns && !usesPanes && (!measured || width >= Self.sidebarWidth + Self.idealFeedWidth + Self.minPostWidth)
    hingeFeedWidth = hinge.map { $0.minX - frame.minX }
    hingeWidth = hinge?.width ?? 0
  }
}

private struct DuoSplitPaneDivider: View {
  let baseWidth: CGFloat
  let totalWidth: CGFloat
  let coordinateSpaceName: String
  @Binding var savedShare: Double
  @GestureState private var dragOffset: CGFloat?

  var body: some View {
    let isDragging = dragOffset != nil
    ZStack {
      Divider()
      Capsule()
        .fill(Color.secondary.opacity(isDragging ? 0.15 : 0.4))
        .frame(width: 4, height: 36)
    }
    .overlay {
      if let dragOffset {
        ZStack {
          Rectangle()
            .fill(Color.accentColor.opacity(0.6))
            .frame(width: 2)
          Capsule()
            .fill(Color.accentColor)
            .frame(width: 5, height: 42)
        }
        .frame(width: DuoSplitDividerGeometry.dividerWidth)
        .offset(x: dragOffset)
        .allowsHitTesting(false)
      }
    }
    .frame(width: DuoSplitDividerGeometry.dividerWidth)
    .contentShape(Rectangle())
    .gesture(
      DragGesture(minimumDistance: 4, coordinateSpace: .named(coordinateSpaceName))
        .updating($dragOffset) { value, state, _ in
          state = DuoSplitDividerGeometry.dragOffset(
            forBaseWidth: baseWidth,
            translation: value.translation.width,
            totalWidth: totalWidth,
          )
        }
        .onEnded { value in
          let offset = DuoSplitDividerGeometry.dragOffset(
            forBaseWidth: baseWidth,
            translation: value.translation.width,
            totalWidth: totalWidth,
          )
          let finalWidth = DuoSplitDividerGeometry.clampedWidth(baseWidth + offset, totalWidth: totalWidth)
          savedShare = Double(DuoSplitDividerGeometry.snappedShare(forWidth: finalWidth, totalWidth: totalWidth))
        },
    )
    .onTapGesture(count: 2) {
      savedShare = 0.5
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Resize feed and post panes")
    .accessibilityValue("\(Int((DuoSplitDividerGeometry.share(forWidth: baseWidth, totalWidth: totalWidth) * 100).rounded())) percent")
    .accessibilityAdjustableAction { direction in
      let step: CGFloat = direction == .increment ? 0.05 : -0.05
      let current = DuoSplitDividerGeometry.share(forWidth: baseWidth, totalWidth: totalWidth)
      let available = DuoSplitDividerGeometry.availablePaneWidth(totalWidth: totalWidth)
      let nextWidth = DuoSplitDividerGeometry.clampedWidth((current + step) * available, totalWidth: totalWidth)
      savedShare = Double(DuoSplitDividerGeometry.share(forWidth: nextWidth, totalWidth: totalWidth))
    }
    .accessibilityAction(named: "Equal Widths") {
      savedShare = 0.5
    }
  }
}

private extension View {
  func hidesNavigationBarOnMac(_ hidden: Bool) -> some View {
    #if targetEnvironment(macCatalyst)
      toolbar(hidden ? .hidden : .automatic, for: .navigationBar)
    #else
      self
    #endif
  }

  @ViewBuilder
  func closesWebPage(_ dest: Router.NavDest, router: Router) -> some View {
    #if targetEnvironment(macCatalyst)
      self
    #else
      if case .web = dest {
        toolbar {
          ToolbarItem(placement: .topBarLeading) {
            Button("Close", systemImage: "xmark") {
              withAnimation { router.closePost() }
            }
          }
        }
      } else {
        self
      }
    #endif
  }

  func hidesSidebarToggleOnMac() -> some View {
    #if targetEnvironment(macCatalyst)
      toolbar(removing: .sidebarToggle)
    #else
      self
    #endif
  }
}
