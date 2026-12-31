import Defaults
import Foundation
import HelioCore
import SafariServices
import SwiftUI
import UIKit

@Observable
class Nav: Identifiable {
  func back() {
    cancelPendingShareLinkResolution()
    activeRouter.goBack()
  }

  func to(_ dest: NavEntry, from place: NavPlace) {
    let signedInUserName: String? = if place.tab == .me, Thread.isMainThread {
      MainActor.assumeIsolated {
        RedditCredentialsManager.shared.selectedCredential?.userName
      }
    } else {
      nil
    }
    to(dest, from: place, signedInUserName: signedInUserName)
  }

  func to(_ dest: NavEntry, from place: NavPlace, signedInUserName: String?) {
    cancelPendingShareLinkResolution()
    if place.tab == .me, dest.route.isProfile(of: signedInUserName) {
      self[.me].resetNavPath()
      return
    }
    if place.tab != activeTab {
      switchTab(to: place.tab)
    }
    self[place.tab].open(dest, from: place.column)
  }

  var frontPlace: NavPlace {
    let router = activeRouter
    return NavPlace(tab: activeTab, column: router.showsPostBesideFeed && !router.postColumn.isEmpty ? .post : .feed)
  }

  func present(_ content: PresentingSheet?) {
    presentingSheet = content
  }

  @ObservationIgnored weak var window: UIWindow?
  let cover = WindowCover()
  private(set) var sceneID: String?

  @ObservationIgnored private var readingSessions: [UUID: ReadingSessionSnapshot] = [:]
  @ObservationIgnored private var lastVisitedFeedByTab: [TabIdentifier: (accountID: UUID, feedName: String)] = [:]

  private static func newRouterForTab(_ tab: TabIdentifier, _ id: UUID) -> Router {
    Router(id: "\(tab.rawValue)TabRouter-\(id.uuidString)")
  }

  enum TabIdentifier: String, Codable, Hashable, CaseIterable, Identifiable, Equatable {
    var id: String {
      self.rawValue
    }

    case posts, inbox, me, search, settings
  }

  enum PresentingSheet: Hashable, Identifiable {
    case onboarding
    case whatsNew
    case redditSignIn(RedditCredential?)
    case editingCredential(CredentialDraft)
    case selectText(RedditMarkdown)
    case translateText(String)
    case report(Post, ScreenAccount?)
    case crosspost(Post, ScreenAccount?, from: NavPlace)
    case userTag(String)
    case composeMessage(String, ScreenAccount?)
    case submitPost(String, ScreenAccount?, from: NavPlace)

    var supportsDuo: Bool {
      switch self {
      case .composeMessage, .submitPost, .crosspost, .translateText: true
      default: false
      }
    }

    var id: String {
      var newID = ""
      switch self {
      case let .editingCredential(draft): newID = draft.id.uuidString
      case .onboarding: newID = "onboarding"
      case .whatsNew: newID = "whats-new"
      case let .redditSignIn(cred): newID = "reddit-sign-in-\(cred?.id.uuidString ?? "new")"
      case let .selectText(text): newID = "select-text-\(text.hashValue)"
      case let .translateText(text): newID = "translate-text-\(text.hashValue)"
      case let .report(post, _): newID = "report-\(post.id)"
      case let .crosspost(post, _, _): newID = "crosspost-\(post.id)"
      case let .userTag(name): newID = "user-tag-\(name)"
      case let .composeMessage(name, _): newID = "compose-\(name)"
      case let .submitPost(name, _, _): newID = "submit-\(name)"
      }
      return "\(newID)-presenting-sheet-Nav"
    }
  }

  var id: UUID
  private var _suppressNextSameTabReset = false
  var activeTab: TabIdentifier {
    willSet {
      cancelPendingShareLinkResolution()
      if activeTab == .inbox, newValue != .inbox {
        inboxRoute.message = nil
        inboxRoute.pendingReply = nil
      }
      if activeTab == newValue {
        if _suppressNextSameTabReset {
          _suppressNextSameTabReset = false
        } else {
          self.activeRouter.resetNavPath()
        }
      }
    }
    didSet {
      if ReadingSessionStore.latestFeedName(in: self[activeTab].fullPath) != nil,
         let entry = lastVisitedFeedByTab[activeTab],
         entry.accountID == RedditCredentialsManager.selectedAccountID
      {
        recordVisitedFeed(entry.feedName, for: activeTab, isExplicitSelection: false)
      }
    }
  }

  var routers: [TabIdentifier: Router]

  var inboxRoute = InboxRoute()
  var searchFocusRequest = 0

  private func switchTab(to tab: TabIdentifier) {
    _suppressNextSameTabReset = true
    activeTab = tab
    Task { @MainActor [weak self] in
      self?._suppressNextSameTabReset = false
    }
  }

  @ObservationIgnored var appSheet: () -> PresentingSheet? = { nil }
  var presentingSheetsQueue: [PresentingSheet] = []
  var presentingSheet: PresentingSheet? {
    get { presentingSheetsQueue.first ?? appSheet() }
    set {
      if let newValue {
        if !presentingSheetsQueue.isEmpty, presentingSheetsQueue.first == newValue {
          presentingSheetsQueue[0] = newValue
        } else {
          presentingSheetsQueue.insert(newValue, at: 0)
        }
      } else if !presentingSheetsQueue.isEmpty {
        presentingSheetsQueue.removeFirst()
      }
    }
  }

  var activeRouter: Router {
    self[activeTab]
  }

  init(activeTab: TabIdentifier = .posts) {
    let id = UUID()
    self.id = id
    self.activeTab = activeTab
    self.routers = Dictionary(uniqueKeysWithValues: TabIdentifier.allCases.map { ($0, Self.newRouterForTab($0, id)) })
    for (tab, router) in routers {
      observeFeedNavigation(on: router, tab: tab)
    }
    cover.nav = self
  }

  private func observeFeedNavigation(on router: Router, tab: TabIdentifier) {
    router.onPathChanged = { [weak self, weak router] in
      self?.cancelPendingShareLinkResolution()
      guard Thread.isMainThread, let router else { return }
      MainActor.assumeIsolated { FeedPrefetch.shared.pathChanged(of: router) }
    }
    router.onFeedVisit = { [weak self] feedName, isExplicitSelection in
      self?.recordVisitedFeed(feedName, for: tab, isExplicitSelection: isExplicitSelection)
    }
    router.onFeedCleared = { [weak self] in
      self?.lastVisitedFeedByTab.removeValue(forKey: tab)
    }
    router.onOpen = { [weak router] dest in
      guard Thread.isMainThread, let router else { return }
      MainActor.assumeIsolated {
        PostCommentsPrefetch.shared.start(for: dest)
        FeedPrefetch.shared.start(for: dest, from: router)
      }
    }
  }

  private func recordVisitedFeed(_ feedName: String, for tab: TabIdentifier, isExplicitSelection: Bool) {
    guard let accountID = RedditCredentialsManager.selectedAccountID else { return }
    if !isExplicitSelection, lastVisitedFeedByTab[tab]?.accountID != accountID {
      return
    }
    lastVisitedFeedByTab[tab] = (accountID, feedName)
    let previous = readingSession(for: accountID)
    keep(ReadingSessionSnapshot(
      accountID: accountID,
      feedName: feedName,
      openPost: ReadingSessionStore.latestPostReference(in: self[tab].fullPath),
      scrollAnchorID: previous?.feedName == feedName ? previous?.scrollAnchorID : nil,
    ))
  }

  private func keep(_ session: ReadingSessionSnapshot) {
    readingSessions[session.accountID] = session
    if Defaults[.BehaviorDefSettings].restoreReadingSession {
      ReadingSessionStore.save(session, window: sceneID)
    }
  }

  func attach(sceneID: String) -> Bool {
    guard self.sceneID != sceneID else { return false }
    self.sceneID = sceneID
    guard Defaults[.BehaviorDefSettings].restoreReadingSession else { return false }
    let hasSavedPlace = RedditCredentialsManager.selectedAccountID.flatMap { ReadingSessionStore.windowSession(accountID: $0, window: sceneID) } != nil
    saveReadingSessions()
    return hasSavedPlace
  }

  func readingSession(for accountID: UUID) -> ReadingSessionSnapshot? {
    if let session = readingSessions[accountID] {
      return session
    }
    return Defaults[.BehaviorDefSettings].restoreReadingSession ? ReadingSessionStore.load(accountID: accountID, window: sceneID) : nil
  }

  func saveReadingSessions() {
    readingSessions.values.forEach(keep)
  }

  func saveScrollAnchor(_ anchorID: String?, in feedName: String) {
    guard let accountID = RedditCredentialsManager.selectedAccountID, var session = readingSession(for: accountID), session.feedName == feedName else { return }
    session.scrollAnchorID = anchorID
    keep(session)
  }

  func forgetReadingSession(for accountID: UUID) {
    readingSessions[accountID] = nil
    lastVisitedFeedByTab = lastVisitedFeedByTab.filter { $0.value.accountID != accountID }
  }

  func navigateTo(_ tab: TabIdentifier, _ dest: NavEntry, _ reset: Bool = true) {
    cancelPendingShareLinkResolution()
    if tab != activeTab {
      switchTab(to: tab)
    }
    if tab == .settings, case .setting = dest.route {
      self[tab].firstSelected = dest
    } else {
      routers[tab]?.navigateTo(dest, reset)
    }
  }

  func openIncomingFeed(named name: String) {
    let dest = NavEntry.feed(Subreddit(name: name))
    let router = self[.posts]
    if activeTab == .posts {
      if router.fullPath.last == dest {
        return
      }
      if router.showsPostBesideFeed, router.feedPanePath.last == dest {
        return
      }
    } else if router.firstSelected == dest {
      selectFeed(dest, popToFeed: true)
      return
    }
    navigateTo(.posts, dest, activeTab != .posts)
  }

  func selectFeed(_ dest: NavEntry, popToFeed: Bool = false) {
    cancelPendingShareLinkResolution()
    if activeTab != .posts {
      switchTab(to: .posts)
    }
    if popToFeed {
      self[.posts].showFeedRoot(dest)
    } else {
      self[.posts].firstSelected = dest
    }
  }

  subscript(tab: TabIdentifier) -> Router {
    let router = self.routers[tab] ?? Self.newRouterForTab(tab, id)
    if self.routers[tab] == nil {
      self.routers[tab] = router
      observeFeedNavigation(on: router, tab: tab)
    }
    return router
  }

  @ObservationIgnored private var shareLinkTask: Task<Void, Never>?
  @ObservationIgnored private var shareLinkGeneration: UInt64 = 0

  func cancelPendingShareLinkResolution() {
    shareLinkTask?.cancel()
    shareLinkTask = nil
    shareLinkGeneration &+= 1
  }

  enum WebLinkSource {
    case link, contentWarning, incoming
  }

  enum WebLinkTarget: Equatable {
    case system(URL), webPage, safariView
  }

  private func fromCommunityPanel(_ place: NavPlace) -> Bool {
    let router = self[place.tab]
    guard place.column == .post, router.pairedTab != nil, router.paneDetails.isEmpty,
          case .subredditInfo = router.fullPath.last?.route else { return false }
    return true
  }

  @MainActor
  func webLinkTarget(for url: URL, from place: NavPlace, source: WebLinkSource) -> WebLinkTarget {
    if source != .incoming, Defaults[.BehaviorDefSettings].openLinksInDefaultBrowser {
      return .system(Self.defaultBrowserURL(for: url))
    }
    guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return .system(url) }
    if source == .contentWarning || Self.opensWebPagesInApp || WebExtensionStore.shared.hasEnabledExtensions
      || (source != .incoming && (fromCommunityPanel(place) || (place.tab == .posts && self[.posts].showsPostBesideFeed)))
    {
      return .webPage
    }
    return .safariView
  }

  private static func defaultBrowserURL(for url: URL) -> URL {
    guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
          let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
          let webURL = parts.url else { return url }
    guard var target = URLComponents(string: unwrapRedirectWrapperURL(webURL.absoluteString)),
          let host = target.host?.lowercased(),
          host == "reddit.com" || host.hasSuffix(".reddit.com") else { return webURL }
    let fragment = target.percentEncodedFragment ?? ""
    let separator = fragment.contains(":~:") ? "&" : ":~:"
    target.percentEncodedFragment = fragment + separator + "open-in-browser"
    return target.url ?? webURL
  }

  @MainActor
  private func openWeb(_ url: URL, from place: NavPlace, source: WebLinkSource = .link) {
    if isImageUrl(url) {
      let viewer = UIHostingController(rootView: ImageView(url: url))
      viewer.overrideUserInterfaceStyle = .dark
      (window ?? UIApplication.shared.firstKeyWindow)?.rootViewController?.present(viewer, animated: true)
    } else {
      openWebFallback(url, from: place, source: source)
    }
  }

  @MainActor
  func openIncoming(_ link: AppURL) {
    switch link {
    case let .reddit(.subreddit(name)):
      openIncomingFeed(named: name)
    case let .reddit(.shareLink(shareURL)):
      resolveShareLink(shareURL, from: frontPlace) { [weak self] resolved in
        guard let self, let link = AppURL(resolved) else { return }
        if case .reddit(.shareLink) = link {
          self.openWebFallback(shareURL, from: frontPlace, source: .incoming)
        } else {
          withAnimation { self.openIncoming(link) }
        }
      }
    case let .reddit(target):
      if let dest = Self.destination(for: target) {
        navigateTo(.posts, dest, activeTab != .posts)
      }
    case let .web(url):
      openWeb(url, from: frontPlace, source: .incoming)
    case let .credential(appID, appSecret):
      if case .editingCredential = presentingSheet {
        return
      }
      let account = RedditCredentialsManager.shared.account(forAPIApp: appID)
      present(.editingCredential(CredentialDraft(account ?? RedditCredential(), app: .init(id: appID, secret: appSecret))))
    case .themeFile:
      break
    }
  }

  @MainActor
  func openWebFallback(_ url: URL, from place: NavPlace, source: WebLinkSource = .link) {
    switch webLinkTarget(for: url, from: place, source: source) {
    case let .system(target):
      UIApplication.shared.open(target)
    case .webPage:
      withAnimation { to(.web(url), from: place) }
    case .safariView:
      let vc = SFSafariViewController(url: url)
      (window ?? UIApplication.shared.firstKeyWindow)?.rootViewController?.present(vc, animated: true)
    }
  }

  @MainActor
  func resolveShareLink(_ shareURL: URL, from place: NavPlace, onResolution: (@MainActor (URL) -> Void)? = nil) {
    cancelPendingShareLinkResolution()
    let generation = shareLinkGeneration
    shareLinkTask = Task { @MainActor [weak self] in
      let resolved = await RedditShareLinkResolver.shared.resolve(shareURL)
      guard !Task.isCancelled, let self, self.shareLinkGeneration == generation else { return }
      if let onResolution {
        onResolution(resolved ?? shareURL)
      } else if let resolved, let dest = Self.linkDestination(for: resolved) {
        if place.tab == .posts || self.fromCommunityPanel(place) {
          withAnimation { self.to(dest, from: place) }
        } else {
          withAnimation { self.navigateTo(.posts, dest, true) }
        }
      } else {
        self.openWebFallback(shareURL, from: place)
      }
    }
  }

  @MainActor
  func openLink(_ url: URL, from place: NavPlace) {
    cancelPendingShareLinkResolution()
    switch AppURL(url) {
    case let .reddit(.shareLink(shareURL)):
      resolveShareLink(shareURL, from: place)
    case let .reddit(target):
      guard let dest = Self.destination(for: target) else { return }
      withAnimation {
        if place.tab == .posts || fromCommunityPanel(place) {
          to(dest, from: place)
        } else {
          navigateTo(.posts, dest, true)
        }
      }
    case let .web(webURL):
      openWeb(webURL, from: place)
    case .credential, .themeFile, nil:
      break
    }
  }

  static let opensWebPagesInApp: Bool = {
    #if targetEnvironment(macCatalyst)
      true
    #else
      false
    #endif
  }()

  static func linkDestination(for url: URL) -> NavEntry? {
    guard case let .reddit(target) = AppURL(url) else { return nil }
    return destination(for: target)
  }

  private static func destination(for target: RedditURLType) -> NavEntry? {
    switch target {
    case let .post(postID, subreddit): .post(Post(id: postID, subreddit: subreddit))
    case let .comment(commentID, postID, subreddit): .post(Post(id: postID, subreddit: subreddit), comment: ThingID(.comment, commentID))
    case let .subreddit(name): .feed(Subreddit(name: name))
    case let .user(username): Author(username).profile
    case .shareLink, .youtube, .other: nil
    }
  }
}

extension View {
  func opensLinksInItsColumn() -> some View {
    modifier(ColumnLinkOpener())
  }
}

private struct ColumnLinkOpener: ViewModifier {
  @Environment(\.navPlace) private var navPlace
  @Environment(\.nav) private var nav

  func body(content: Content) -> some View {
    content.environment(\.openURL, OpenURLAction { url in
      nav.openLink(url, from: navPlace)
      return .handled
    })
  }
}
