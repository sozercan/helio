import Foundation
import SwiftUI

class ViewControllerHolder {
  private var navigationControllers = NSHashTable<UINavigationController>.weakObjects()
  private var swipeAnywhereEnabled = false

  func attach(_ controller: UIViewController) {
    for nav in Self.ancestorNavigationControllers(of: controller) {
      navigationControllers.add(nav)
      updateContentPopGesture(on: nav)
    }
  }

  private static func ancestorNavigationControllers(of controller: UIViewController) -> [UINavigationController] {
    var result: [UINavigationController] = []
    var current: UIViewController? = controller
    while let candidate = current {
      if let nav = candidate as? UINavigationController, !result.contains(where: { $0 === nav }) {
        result.append(nav)
      }
      if let nav = candidate.navigationController, !result.contains(where: { $0 === nav }) {
        result.append(nav)
      }
      current = candidate.parent
    }
    return result
  }

  func setSwipeAnywhereEnabled(_ enabled: Bool) {
    swipeAnywhereEnabled = enabled
    updateContentPopGestures()
  }

  func updateContentPopGestures() {
    for nav in navigationControllers.allObjects {
      updateContentPopGesture(on: nav)
    }
  }

  func scheduleContentPopGestureUpdate() {
    updateContentPopGestures()
    Task { @MainActor [weak self] in
      self?.updateContentPopGestures()
    }
  }

  private func updateContentPopGesture(on nav: UINavigationController) {
    nav.interactiveContentPopGestureRecognizer?.isEnabled = swipeAnywhereEnabled
  }
}

@Observable
class Router {
  let id: String

  enum Column {
    case feed, post
  }

  struct CompactPathEntry: Hashable {
    let dest: NavEntry
    let column: Column
  }

  var firstIsSidebarSelection = false

  var showsPostBesideFeed = false
  var usesDuoPanes = false
  var pinsPost = false
  var activePane: Column = .post
  private var parkedPost: [NavEntry] = []
  private(set) var foldedIntoFeed = false

  func transitionPanes(from old: SplitLayout, to new: SplitLayout) {
    if new.showsColumns {
      foldedIntoFeed = false
    } else if old.usesPanes {
      foldedIntoFeed = !new.supportsDuoSingleView && paneRootIndex == nil && activePane == .feed && !postColumn.isEmpty && !feedStack.isEmpty
    }
  }

  private var pinnedColumn: [NavEntry] {
    pinsPost && showsPostBesideFeed ? postColumn : []
  }

  var pairedTab: Nav.TabIdentifier?

  var paneRootIndex: Int? {
    entries.lastIndex { $0.route.ownsDuoPanes }
  }

  var paneRootPath: [NavEntry] {
    get { paneRootIndex.map { Array(entries.prefix($0 + 1)) } ?? [] }
    set { fullPath = newValue }
  }

  var paneDetails: [NavEntry] {
    get { Array(entries.dropFirst(paneRootIndex.map { $0 + 1 } ?? 0)) }
    set {
      if newValue != paneDetails {
        fullPath = paneRootPath + newValue
      }
    }
  }

  var canBrowseDirectory: Bool {
    postColumn.isEmpty && (entries.isEmpty || (entries.count == 1 && entries.first?.route.isFeed == true))
  }

  var showsProfileShortcut: Bool {
    switch entries.first?.route {
    case .modQueue, .recentlyRead, .friends: true
    default: false
    }
  }

  private var primaryCount: Int {
    if pairedTab != nil, let paneRootIndex {
      return paneRootIndex + 1
    }
    return pairedTab == .me && showsProfileShortcut ? 1 : 0
  }

  var tabPrimaryPath: [NavEntry] {
    get { Array(entries.prefix(primaryCount)) }
    set { fullPath = newValue }
  }

  var tabSelection: NavEntry? {
    entries.dropFirst(primaryCount).first
  }

  var tabDetailPath: [NavEntry] {
    get { Array(entries.dropFirst(primaryCount + 1)) }
    set { fullPath = entries.prefix(primaryCount + 1) + newValue }
  }

  @ObservationIgnored var onFeedVisit: ((String, Bool) -> Void)?
  @ObservationIgnored var onFeedCleared: (() -> Void)?
  @ObservationIgnored var onPathChanged: (() -> Void)?
  @ObservationIgnored var onOpen: ((NavEntry) -> Void)?

  private var entries: [NavEntry] = []

  private(set) var isAtRoot = true

  var navController = ViewControllerHolder()

  init(id: String) {
    self.id = id
  }

  var fullPath: [NavEntry] {
    get { entries }
    set { setPath(newValue) }
  }

  private func setPath(_ path: [NavEntry], choosing chosen: NavEntry? = nil) {
    let oldPost = postColumn.first
    foldedIntoFeed = false
    parkedPost = []
    entries = path.enumerated().map { index, entry in
      entries.indices.contains(index) ? entry.keeping(entries[index]) : entry
    }
    if postColumn.first != oldPost {
      pinsPost = false
      activePane = .post
    }
    onPathChanged?()
    if entries.isEmpty != isAtRoot {
      isAtRoot = entries.isEmpty
    }
    navController.scheduleContentPopGestureUpdate()
    if let chosen, let feedName = ReadingSessionStore.feedIdentifier(for: chosen) {
      onFeedVisit?(feedName, true)
    } else if let feedName = ReadingSessionStore.latestFeedName(in: entries) {
      onFeedVisit?(feedName, false)
    } else {
      onFeedCleared?()
    }
  }

  var firstSelected: NavEntry? {
    get { fullPath.first }
    set {
      guard let newValue else {
        fullPath = []
        return
      }
      reportOpen(newValue)
      setPath(newValue == fullPath.first ? [newValue] + path : [newValue] + pinnedColumn, choosing: newValue)
    }
  }

  func launch(into dest: NavEntry?) {
    if let dest {
      setPath([dest], choosing: dest)
    }
  }

  func showFeedRoot(_ dest: NavEntry, then next: NavEntry? = nil) {
    if next == nil {
      reportOpen(dest)
    }
    setPath([dest] + (next.map { [$0] } ?? pinnedColumn), choosing: dest)
  }

  var path: [NavEntry] {
    get { Array(fullPath.dropFirst()) }
    set { fullPath = fullPath.prefix(1) + newValue }
  }

  var canGoBack: Bool {
    if !parkedPost.isEmpty {
      return true
    }
    guard firstIsSidebarSelection, let first = fullPath.first else { return !fullPath.isEmpty }
    if case .setting = first.route {
      return fullPath.count > 1
    }
    return fullPath.count > (first.route.isFeed ? 1 : 0)
  }

  func goBack() {
    if foldedIntoFeed || !parkedPost.isEmpty {
      withAnimation { compactPath.removeLast() }
      return
    }
    if canGoBack {
      _ = withAnimation { self.fullPath.removeLast() }
    }
  }

  func resetNavPath() {
    withAnimation { self.fullPath.removeAll() }
  }

  func openAdjacentPost(_ dest: NavEntry) {
    if pinsPost, showsPostBesideFeed {
      open(dest, from: .feed)
      return
    }
    guard !fullPath.isEmpty else {
      navigateTo(dest)
      return
    }
    reportOpen(dest)
    fullPath = feedStack + [dest]
  }

  private func reportOpen(_ dest: NavEntry) {
    if !fullPath.contains(dest) {
      onOpen?(dest)
    }
  }

  func open(_ dest: NavEntry, from column: Column) {
    if usesDuoPanes, dest.route.ownsDuoPanes {
      activePane = .post
      navigateTo(dest)
      return
    }
    if usesDuoPanes, column == .feed, paneRootIndex != nil {
      reportOpen(dest)
      setPath(paneRootPath + [dest], choosing: dest)
      return
    }
    if foldedIntoFeed {
      reportOpen(dest)
      setPath(feedStack + [dest], choosing: dest)
      return
    }
    if column == .post, entries.isEmpty, !parkedPost.isEmpty {
      reportOpen(dest)
      parkedPost.append(dest)
      return
    }
    if column == .feed, pairedTab != nil {
      reportOpen(dest)
      setPath(tabPrimaryPath + [dest], choosing: dest)
      return
    }
    guard column == .feed, showsPostBesideFeed, !fullPath.isEmpty else {
      navigateTo(dest)
      return
    }
    reportOpen(dest)
    if dest.route.opensInPostColumn {
      activePane = .post
      let pinned = pinnedColumn.prefix(1).filter { $0 != dest }
      setPath(feedStack + pinned + [dest], choosing: dest)
    } else {
      setPath(feedStack + [dest] + postColumn, choosing: dest)
    }
  }

  func navigateTo(_ dest: NavEntry, _ reset: Bool = false) {
    reportOpen(dest)
    setPath((reset ? Array(fullPath.prefix(1)) : fullPath) + [dest], choosing: dest)
  }

  func feedColumnShowsBeside(subredditNamed name: SubredditName) -> Bool {
    guard showsPostBesideFeed, let top = feedPath.last ?? fullPath.first, case let .feed(feed) = top.route else { return false }
    return feed == .subreddit(name)
  }

  private var feedStack: [NavEntry] {
    Array(fullPath.prefix(postColumnStart ?? fullPath.count))
  }

  var postColumnStart: Int? {
    fullPath.indices.dropFirst().first { fullPath[$0].route.opensInPostColumn }
  }

  var postColumn: [NavEntry] {
    postColumnStart.map { Array(fullPath[$0...]) } ?? (entries.isEmpty ? parkedPost : [])
  }

  var compactPath: [CompactPathEntry] {
    get {
      let postStart = entries.isEmpty && !parkedPost.isEmpty ? 0 : postColumnStart
      let shown = foldedIntoFeed ? feedStack : entries.isEmpty ? parkedPost : fullPath
      return shown.enumerated().map { index, dest in
        CompactPathEntry(dest: dest, column: postStart.map { index >= $0 } == true ? .post : .feed)
      }
    }
    set {
      guard newValue != compactPath else { return }
      let path = newValue.map(\.dest)
      if entries.isEmpty, !parkedPost.isEmpty, !path.isEmpty {
        parkedPost = path
      } else {
        fullPath = path
      }
    }
  }

  var feedPath: [NavEntry] {
    get { Array(feedStack.dropFirst()) }
    set {
      guard let feed = fullPath.first else { return }
      fullPath = [feed] + newValue + postColumn
    }
  }

  var postPath: [NavEntry] {
    get { Array(postColumn.dropFirst()) }
    set {
      if entries.isEmpty, let first = parkedPost.first {
        parkedPost = [first] + newValue
        return
      }
      guard let start = postColumnStart else { return }
      fullPath = Array(fullPath[...start]) + newValue
    }
  }

  var feedPanePath: [NavEntry] {
    get { feedStack }
    set {
      let held = pinnedColumn
      fullPath = newValue.isEmpty ? [] : newValue + postColumn
      if newValue.isEmpty, !held.isEmpty {
        parkedPost = held
        pinsPost = true
      }
    }
  }

  func feedPaneChanged(to path: [NavEntry], showsSource: Bool, browsesDirectory: Bool) {
    guard !showsSource else { return }
    if browsesDirectory, path.isEmpty, feedPanePath.count == 1, !pinsPost, !postColumn.isEmpty {
      closePost()
    } else {
      feedPanePath = path
    }
  }

  func closePost() {
    parkedPost = []
    pinsPost = false
    if postColumnStart != nil {
      fullPath = feedStack
    }
  }
}
