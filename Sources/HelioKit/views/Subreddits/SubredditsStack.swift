import Defaults
import SwiftUI

extension EnvironmentValues {
  @Entry var duoSingleView: Binding<Bool>?
  @Entry var duoDirectory: Binding<Bool>?
  @Entry var duoExpand: Binding<Router.Column?>?
  @Entry var duoSource: Binding<NavEntry?>?
  @Entry var duoSwap: Binding<Bool>?
}

struct SubredditsStack: View {
  @State var router: Router
  @Default(.BehaviorDefSettings) private var behaviorDefSettings
  @State private var columnVisibility: NavigationSplitViewVisibility = .all
  @Environment(\.useTheme) private var selectedTheme
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(\.windowMetrics) private var windowMetrics
  @Environment(\.nav) private var nav
  @Environment(\.screenAccount) private var account
  private final class FrameBox {
    var frame: CGRect = .zero
  }

  @State private var layout = SplitLayout(sizeClass: nil, frame: .zero, division: nil)
  @State private var panesFrame: CGRect = .zero
  @State private var lastFrame = FrameBox()

  init(router: Router) {
    self._router = .init(initialValue: router)
  }

  @State private var loaded = false
  @State private var stack = Stack()
  @State private var expanded: Router.Column?
  @State private var source: NavEntry?
  @AppStorage("Helio.DuoSwapSides") private var swapped = false
  @Environment(\.layoutDirection) private var direction
  @AppStorage("Helio.DuoSingleView") private var duoSingleView = false
  @AppStorage("Helio.DuoDirectory") private var duoDirectory = false
  @AppStorage(DuoSplitDividerGeometry.defaultShareKey) private var savedDuoFeedShare: Double = 0

  var body: some View {
    let currentLayout = layout
    Group {
      if currentLayout.usesPanes {
        panes(currentLayout)
      } else if currentLayout.showsColumns {
        splitView(currentLayout)
      } else {
        compactStack
      }
    }
    .environment(\.screenStack, stack)
    .environment(\.duoSingleView, currentLayout.supportsDuoSingleView ? $duoSingleView : nil)
    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { newFrame in
      lastFrame.frame = newFrame
      updateLayout()
      chooseLaunchFeed()
    }
    .onChange(of: nav.sceneID) {
      chooseLaunchFeed()
    }
    .onChange(of: horizontalSizeClass) { updateLayout() }
    .onChange(of: windowMetrics.divisionFrame) { updateLayout() }
    .onChange(of: windowMetrics.divisionActive) { updateLayout() }
    .onChange(of: duoSingleView) { updateLayout() }
    .onChange(of: currentLayout.showsColumns, initial: true) { _, showsColumns in
      router.showsPostBesideFeed = showsColumns
    }
    .onChange(of: currentLayout.usesPanes, initial: true) { _, usesPanes in
      router.usesDuoPanes = usesPanes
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

  private func updateLayout() {
    let frame = lastFrame.frame
    let next = SplitLayout(sizeClass: horizontalSizeClass, frame: frame, division: windowMetrics.divisionFrame, folded: windowMetrics.divisionActive, duoSingleView: duoSingleView)
    if next != layout {
      router.transitionPanes(from: layout, to: next)
      if !next.usesPanes || next.fold != nil {
        expanded = nil
      }
      if !next.usesPanes {
        source = nil
      }
      layout = next
    }
    if next.usesPanes, panesFrame != frame {
      panesFrame = frame
    }
  }

  private final class Stack {}

  private var compactStack: some View {
    NavigationStack(path: $router.compactPath) {
      subsList(inSidebar: false)
        .navigationDestination(for: Router.CompactPathEntry.self) { entry in
          RouterDestinationView(dest: entry.dest, place: .posts(entry.column), tabID: .posts)
        }
    }
    .environment(\.navPlace, .posts(.feed))
    .columnContentWidth()
  }

  private func splitView(_ layout: SplitLayout) -> some View {
    NavigationSplitView(columnVisibility: $columnVisibility) {
      subsList(inSidebar: true)
    } content: {
      NavigationStack(path: $router.feedPath) {
        feedRoot
          .injectInTabDestinations(.posts(.feed), measuresWidth: true)
          .hidesSidebarToggleOnMac()
      }
      .environment(\.navPlace, .posts(.feed))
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
    let totalWidth = panesFrame.width
    let share: CGFloat? = savedDuoFeedShare > 0 ? CGFloat(savedDuoFeedShare) : nil
    let settledFeedWidth = DuoSplitDividerGeometry.resolvedFeedWidth(
      savedShare: share,
      totalWidth: totalWidth,
      defaultWidth: layout.feedPaneWidth,
    )
    let canResize = layout.fold == nil && DuoSplitDividerGeometry.canResize(totalWidth: totalWidth)
    let fallbackBase = DuoSplitDividerGeometry.availablePaneWidth(totalWidth: totalWidth) / 2
    let baseWidth = settledFeedWidth ?? fallbackBase
    let stacked = layout.stacksPanes
    let destination = router.paneRootPath.last.flatMap { DuoDestination(entry: $0, stack: stack) }
    let directory = duoDirectory && router.canBrowseDirectory && expanded == nil
    let reversed = swapped && !stacked
    let full = expanded != nil
    let feedOnRight = !stacked && (reversed != (direction == .rightToLeft))
    let feedLength = layout.fold.map { feedOnRight ? totalWidth - $0.feedLength - $0.gap : $0.feedLength } ?? settledFeedWidth
    let arrangement = stacked ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
    return arrangement {
      if expanded != .post {
        feedPane(paired: destination != nil, directory: directory)
          .environment(\.layoutDirection, direction)
          .environment(\.paneHingeEdges, stacked || full ? [] : reversed ? .leading : .trailing)
          .frame(
            width: stacked || full ? nil : feedLength,
            height: stacked ? layout.fold?.feedLength : nil,
          )
          .gesture(PaneTouch(router: router, column: source == nil ? .feed : .post))
      }
      if full {
        EmptyView()
      } else if let fold = layout.fold {
        Divider()
          .frame(width: stacked ? nil : fold.gap, height: stacked ? fold.gap : nil)
      } else if canResize {
        DuoSplitPaneDivider(
          baseWidth: baseWidth,
          totalWidth: totalWidth,
          coordinateSpaceName: Self.panesCoordinateSpace,
          savedShare: $savedDuoFeedShare,
          reversed: feedOnRight,
        )
        .contextMenu { dividerMenu(layout) }
        .zIndex(1)
      } else {
        Divider()
      }
      if expanded != .feed {
        detailPane(layout, destination: destination, directory: directory)
          .environment(\.layoutDirection, direction)
          .environment(\.paneHingeEdges, stacked || full ? [] : reversed ? .trailing : .leading)
          .environment(\.horizontalSizeClass, .compact)
          .gesture(PaneTouch(router: router, column: .post))
      }
    }
    .environment(\.layoutDirection, reversed ? (direction == .leftToRight ? .rightToLeft : .leftToRight) : direction)
    .environment(\.duoExpand, layout.fold == nil && destination == nil && !directory ? $expanded : nil)
    .environment(\.duoDirectory, destination == nil ? $duoDirectory : nil)
    .onChange(of: duoDirectory) { expanded = nil }
    .onChange(of: router.paneRootIndex) {
      source = nil
      expanded = nil
    }
    .onChange(of: expanded) {
      if let expanded {
        router.activePane = expanded
        source = nil
      }
    }
    .onChange(of: source) {
      if source != nil {
        router.activePane = .post
      }
    }
    .onChange(of: router.activePane) {
      if expanded == .feed, router.activePane == .post {
        expanded = nil
      }
    }
    .environment(\.duoSwap, stacked || full ? nil : $swapped)
    .environment(\.duoSource, full ? nil : $source)
    .onChange(of: router.feedPanePath.last) {
      if expanded == .feed {
        expanded = nil
      }
    }
    .onChange(of: router.postColumn.first) { _, post in
      source = nil
      if expanded == .feed, post != nil {
        expanded = nil
      }
      if expanded == .post, post == nil {
        expanded = nil
      }
    }
    .coordinateSpace(name: Self.panesCoordinateSpace)
  }

  @ViewBuilder
  private func detailPane(_ layout: SplitLayout, destination: DuoDestination?, directory: Bool) -> some View {
    if let destination {
      DuoDetailStack(destination: destination, router: router, place: .posts(.post))
        .environment(\.duoSource, nil)
        .environment(\.duoExpand, nil)
    } else if directory {
      NavigationStack {
        feedRoot.ignoresPaneHingeInsets()
      }
      .environment(\.navPlace, .posts(.feed))
      .columnContentWidth()
    } else {
      postColumn(layout)
    }
  }

  @ViewBuilder
  private func dividerMenu(_ layout: SplitLayout) -> some View {
    Button("Equal Widths", systemImage: "rectangle.split.2x1") { savedDuoFeedShare = 0.5 }
    Button("Wider Feed", systemImage: "sidebar.right") { savedDuoFeedShare = 0.6 }
    Button("Wider Post", systemImage: "sidebar.left") { savedDuoFeedShare = 0.4 }
    Button("Swap Sides", systemImage: "arrow.left.arrow.right") { swapped.toggle() }
    Toggle("Browse Communities", systemImage: "sidebar.left", isOn: $duoDirectory)
    if layout.supportsDuoSingleView {
      Toggle("Single View", systemImage: "rectangle", isOn: $duoSingleView)
    }
  }

  private func feedPane(paired: Bool, directory: Bool) -> some View {
    let path = Binding<[NavEntry]>(get: {
      directory ? [] : paired ? router.paneRootPath : router.feedPanePath
    }, set: { path in
      if directory {
        return
      }
      if paired {
        router.paneRootPath = path
      } else if duoDirectory, path.isEmpty, router.feedPanePath.count == 1, !router.pinsPost, !router.postColumn.isEmpty {
        router.closePost()
      } else {
        router.feedPanePath = path
      }
    })
    return NavigationStack(path: path) {
      subsList(inSidebar: directory)
        .ignoresPaneHingeInsets()
        .injectInTabDestinations(.posts(.feed))
        .navigationDestination(item: $source) { entry in
          if let ref = entry.route.post {
            DuoSourcePane(post: entry.post(ref), state: entry.state(in: stack), dismiss: { source = nil })
          }
        }
    }
    .environment(\.navPlace, .posts(.feed))
    .environment(\.readingPane, paired ? .details : .combined)
    .columnContentWidth()
    .environment(\.horizontalSizeClass, .compact)
  }

  @ViewBuilder
  private func subsList(inSidebar: Bool) -> some View {
    if let accountID = account?.id {
      Subreddits(firstDestination: sidebarSelection(inSidebar: inSidebar), loaded: loaded, currentCredentialID: accountID, inSidebar: inSidebar)
        .id("subreddits-list-\(accountID)")
        .attachViewControllerToRouter(tabID: .posts)
        .environment(\.navPlace, .posts(.feed))
        .hidesSidebarToggleOnMac()
    }
  }

  private func postColumn(_ layout: SplitLayout) -> some View {
    NavigationStack(path: $router.postPath) {
      Group {
        if let post = router.postColumn.first {
          RouterDestinationView(dest: post, place: .posts(.post))
            .toolbar {
              if duoDirectory, layout.usesPanes, router.postPath.isEmpty, router.feedPanePath.count == 1, !router.pinsPost {
                ToolbarItem(placement: .topBarLeading) {
                  Button("Back to Communities", systemImage: "chevron.backward") { router.closePost() }
                }
              }
            }
            .environment(\.isBesideFeedPane, layout.usesPanes && expanded == nil)
            .environment(\.duoShowsSource, layout.usesPanes && source == post && expanded == nil)
            .id(post.route)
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
      .injectInTabDestinations(.posts(.post), measuresWidth: true)
    }
    .environment(\.navPlace, .posts(.post))
    .columnContentWidth()
  }

  private func chooseLaunchFeed() {
    guard !loaded, nav.sceneID != nil, layout.measured else { return }
    let savedSnapshot: ReadingSessionSnapshot? = if behaviorDefSettings.restoreReadingSession,
                                                    let accountID = account?.id
    {
      nav.readingSession(for: accountID)
    } else {
      nil
    }
    let restoredDestination: NavEntry? = if let savedSnapshot {
      ReadingSessionStore.destination(forSavedFeedName: savedSnapshot.feedName, accountID: savedSnapshot.accountID)
    } else {
      nil
    }
    if router.firstSelected == nil, let restoredDestination {
      router.launch(into: Self.supportedFeed(restoredDestination, forYouAvailable: RedditAPI.supportsForYou(RedditCredentialsManager.shared.selectedCredential)))
      if let openPost = savedSnapshot?.openPost,
         let postDestination = ReadingSessionStore.postDestination(for: openPost)
      {
        router.fullPath.append(postDestination)
      }
    } else if let feed = Self.launchFeed(defaultFeed: behaviorDefSettings.preferenceDefaultFeed, showsColumns: layout.showsColumns, current: router.firstSelected, forYouAvailable: RedditAPI.supportsForYou(RedditCredentialsManager.shared.selectedCredential)) {
      router.launch(into: feed)
    }
    FeedPrefetch.shared.launched(into: router)
    withAnimation {
      loaded = true
    }
  }

  static func launchFeed(defaultFeed: Feed?, showsColumns: Bool, current: NavEntry?, forYouAvailable: Bool = true) -> NavEntry? {
    guard current == nil else { return nil }
    if let defaultFeed {
      return supportedFeed(.feed(QuickAction.subreddit(for: defaultFeed)), forYouAvailable: forYouAvailable)
    }
    return showsColumns ? .feed(Subreddit(.home)) : nil
  }

  static func supportedFeed(_ dest: NavEntry?, forYouAvailable: Bool) -> NavEntry? {
    if !forYouAvailable, dest?.route == .feed(.forYou) {
      return .feed(Subreddit(.home))
    }
    return dest
  }

  private func sidebarSelection(inSidebar: Bool) -> Binding<NavEntry?> {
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
    if let feed = router.firstSelected {
      RouterDestinationView(dest: feed, place: .posts(.feed), tabID: .posts)
        .id(feed.route)
    } else {
      ContentUnavailableView("No Feed Selected", systemImage: "rectangle.stack", description: Text("Pick a feed or subreddit."))
        .readableWidth()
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
  let supportsDuoSingleView: Bool
  let fitsSidebar: Bool
  let measured: Bool
  let hingeFeedWidth: CGFloat?
  let hingeWidth: CGFloat
  let fold: Fold?

  struct Fold: Equatable {
    let axis: Axis
    let feedLength: CGFloat
    let gap: CGFloat
  }

  var stacksPanes: Bool {
    fold?.axis == .vertical
  }

  var feedPaneWidth: CGFloat? {
    hingeFeedWidth.map { min($0 + hingeWidth / 2, Self.idealFeedWidth) }
  }

  var sidebarBesideFeed: Bool {
    showsColumns && !usesPanes
  }

  init(sizeClass: UserInterfaceSizeClass?, frame: CGRect, division: CGRect?, folded: Bool = false, duoSingleView: Bool = false) {
    let width = frame.width
    let measured = width > 0
    self.measured = measured
    let column = division.flatMap { $0.height > $0.width ? $0 : nil }
    let hinge = column.flatMap { measured && $0.minX > frame.minX && $0.maxX < frame.maxX ? $0 : nil }
    fold = if !folded {
      nil
    } else if let hinge {
      Fold(axis: .horizontal, feedLength: hinge.minX - frame.minX, gap: hinge.width)
    } else if let division, column == nil, division.minY > frame.minY, division.maxY < frame.maxY {
      Fold(axis: .vertical, feedLength: division.minY - frame.minY, gap: division.height)
    } else {
      nil
    }
    supportsDuoSingleView = hinge != nil && fold == nil && width > frame.height
    let singleView = supportsDuoSingleView && duoSingleView
    usesPanes = !singleView && (fold != nil || (measured ? hinge != nil : column != nil))
    showsColumns = !singleView && (usesPanes || (sizeClass != .compact && (!measured || width >= Self.minFeedWidth + Self.minPostWidth)))
    fitsSidebar = showsColumns && !usesPanes && (!measured || width >= Self.sidebarWidth + Self.idealFeedWidth + Self.minPostWidth)
    hingeFeedWidth = hinge.map { $0.minX - frame.minX }
    hingeWidth = hinge?.width ?? 0
  }
}

private struct PaneTouch: UIGestureRecognizerRepresentable {
  let router: Router
  let column: Router.Column

  func makeUIGestureRecognizer(context: Context) -> Recognizer {
    let recognizer = Recognizer(target: nil, action: nil)
    recognizer.cancelsTouchesInView = false
    recognizer.delaysTouchesEnded = false
    updateUIGestureRecognizer(recognizer, context: context)
    return recognizer
  }

  func updateUIGestureRecognizer(_ recognizer: Recognizer, context: Context) {
    recognizer.router = router
    recognizer.column = column
  }

  func handleUIGestureRecognizerAction(_ recognizer: Recognizer, context: Context) {}

  final class Recognizer: UIGestureRecognizer {
    weak var router: Router?
    var column: Router.Column = .feed

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
      if router?.activePane != column {
        router?.activePane = column
      }
      state = .failed
    }
  }
}

private struct DuoSplitPaneDivider: View {
  let baseWidth: CGFloat
  let totalWidth: CGFloat
  let coordinateSpaceName: String
  @Binding var savedShare: Double
  let reversed: Bool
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
        .offset(x: reversed ? -dragOffset : dragOffset)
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
            translation: reversed ? -value.translation.width : value.translation.width,
            totalWidth: totalWidth,
          )
        }
        .onEnded { value in
          let offset = DuoSplitDividerGeometry.dragOffset(
            forBaseWidth: baseWidth,
            translation: reversed ? -value.translation.width : value.translation.width,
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
  func closesWebPage(_ dest: NavEntry, router: Router) -> some View {
    #if targetEnvironment(macCatalyst)
      self
    #else
      if case .web = dest.route {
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
