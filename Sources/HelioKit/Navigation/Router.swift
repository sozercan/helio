import Foundation
import SwiftUI

class ViewControllerHolder: Identifiable, Equatable {
  static func == (lhs: ViewControllerHolder, rhs: ViewControllerHolder) -> Bool {
    lhs.id == rhs.id
  }

  var id: String {
    "ctrl-holder-\(self.routerID)"
  }

  let routerID: String
  private var navigationControllers = NSHashTable<UINavigationController>.weakObjects()
  private var swipeAnywhereEnabled = false

  init(routerID: String) {
    self.routerID = routerID
  }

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
class Router: Hashable, Equatable, Identifiable {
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

  @ObservationIgnored var onFeedVisit: ((String, Bool) -> Void)?
  @ObservationIgnored var onFeedCleared: (() -> Void)?
  @ObservationIgnored var onPathChanged: (() -> Void)?
  @ObservationIgnored var onOpen: ((NavEntry) -> Void)?

  private var entries: [NavEntry] = []

  private(set) var isAtRoot = true

  var navController: ViewControllerHolder

  init(id: String) {
    self.id = id
    self.navController = ViewControllerHolder(routerID: id)
  }

  var fullPath: [NavEntry] {
    get { entries }
    set { setPath(newValue) }
  }

  private func setPath(_ path: [NavEntry], choosing chosen: NavEntry? = nil) {
    entries = path.enumerated().map { index, entry in
      entries.indices.contains(index) ? entry.keeping(entries[index]) : entry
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
      setPath(newValue == fullPath.first ? [newValue] + path : [newValue], choosing: newValue)
    }
  }

  func showFeedRoot(_ dest: NavEntry, then next: NavEntry? = nil) {
    setPath([dest] + [next].compactMap(\.self), choosing: dest)
  }

  var path: [NavEntry] {
    get { Array(fullPath.dropFirst()) }
    set { fullPath = fullPath.prefix(1) + newValue }
  }

  var canGoBack: Bool {
    guard firstIsSidebarSelection, let first = fullPath.first else { return !fullPath.isEmpty }
    if case .setting = first.route {
      return fullPath.count > 1
    }
    return fullPath.count > (first.route.isFeed ? 1 : 0)
  }

  func goBack() {
    if canGoBack {
      _ = withAnimation { self.fullPath.removeLast() }
    }
  }

  func resetNavPath() {
    withAnimation { self.fullPath.removeAll() }
  }

  func openAdjacentPost(_ dest: NavEntry) {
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
    guard column == .feed, showsPostBesideFeed, !fullPath.isEmpty else {
      navigateTo(dest)
      return
    }
    reportOpen(dest)
    setPath(feedStack + [dest] + (dest.route.opensInPostColumn ? [] : postColumn), choosing: dest)
  }

  func navigateTo(_ dest: NavEntry, _ reset: Bool = false) {
    reportOpen(dest)
    setPath((reset ? Array(fullPath.prefix(1)) : fullPath) + [dest], choosing: dest)
  }

  func feedColumnShowsBeside(subredditNamed name: SubredditName) -> Bool {
    guard showsPostBesideFeed, let top = feedPath.last ?? fullPath.first, case let .feed(feed) = top.route else { return false }
    return feed == .subreddit(name) && top.subreddit(feed).data != nil
  }

  private var feedStack: [NavEntry] {
    Array(fullPath.prefix(postColumnStart ?? fullPath.count))
  }

  var postColumnStart: Int? {
    fullPath.indices.dropFirst().first { fullPath[$0].route.opensInPostColumn }
  }

  var postColumn: [NavEntry] {
    postColumnStart.map { Array(fullPath[$0...]) } ?? []
  }

  var compactPath: [CompactPathEntry] {
    get {
      let postStart = postColumnStart
      return fullPath.enumerated().map { index, dest in
        CompactPathEntry(dest: dest, column: postStart.map { index >= $0 } == true ? .post : .feed)
      }
    }
    set {
      fullPath = newValue.map(\.dest)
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
      guard let start = postColumnStart else { return }
      fullPath = Array(fullPath[...start]) + newValue
    }
  }

  var feedPanePath: [NavEntry] {
    get { feedStack }
    set { fullPath = newValue.isEmpty ? [] : newValue + postColumn }
  }

  func closePost() {
    if postColumnStart != nil {
      fullPath = feedStack
    }
  }

  static func == (lhs: Router, rhs: Router) -> Bool {
    lhs.id == rhs.id
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(id)
    hasher.combine(firstSelected)
    hasher.combine(path)
  }
}
