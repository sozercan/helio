import Combine
import Defaults
import Foundation
import SafariServices
import SwiftUI
import UIKit

@Observable
class Nav: Identifiable, Equatable {
  func back() {
    cancelPendingShareLinkResolution()
    activeRouter.goBack()
  }

  func to(_ dest: Router.NavDest, _ reset: Bool = false, from column: Router.Column? = nil) {
    let signedInUserName: String? = if activeTab == .me, Thread.isMainThread {
      MainActor.assumeIsolated {
        let account = RedditCredentialsManager.shared.selectedCredential
        let profile = RedditCredentialsManager.profile
        return Self.signedInUserName(account: account?.authorizationID, accountName: account?.userName, profile: profile.authorizationID, profileName: profile.user?.data?.name)
      }
    } else {
      nil
    }
    to(dest, reset, from: column, signedInUserName: signedInUserName)
  }

  static func signedInUserName<Authorization: Equatable>(account: Authorization?, accountName: String?, profile: Authorization?, profileName: String?) -> String? {
    if let accountName {
      return accountName
    }
    guard let account, profile == account else { return nil }
    return profileName
  }

  func to(_ dest: Router.NavDest, _ reset: Bool = false, from column: Router.Column? = nil, signedInUserName: String?) {
    cancelPendingShareLinkResolution()
    if activeTab == .me, dest.isProfile(of: signedInUserName) {
      activeRouter.resetNavPath()
      return
    }
    activeRouter.navigateTo(dest, reset, from: column)
  }

  func present(_ content: PresentingSheet?) {
    presentingSheet = content
  }

  @ObservationIgnored weak var window: UIWindow?

  @ObservationIgnored private var lastVisitedFeedByAccount: [UUID: (tab: TabIdentifier, feedName: String)] = [:]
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

  enum PresentingSheet: Codable, Hashable, Identifiable, Equatable {
    case onboarding
    case whatsNew
    case redditSignIn(RedditCredential?)
    case editingCredential(RedditCredential)
    case selectText(String)
    case translateText(String)
    case report(Post)
    case crosspost(Post)
    case userTag(String)
    case composeMessage(String)

    var id: String {
      var newID = ""
      switch self {
      case let .editingCredential(cred): newID = cred.id.uuidString
      case .onboarding: newID = "onboarding"
      case .whatsNew: newID = "whats-new"
      case let .redditSignIn(cred): newID = "reddit-sign-in-\(cred?.id.uuidString ?? "new")"
      case let .selectText(text): newID = "select-text-\(text.hashValue)"
      case let .translateText(text): newID = "translate-text-\(text.hashValue)"
      case let .report(post): newID = "report-\(post.id)"
      case let .crosspost(post): newID = "crosspost-\(post.id)"
      case let .userTag(name): newID = "user-tag-\(name)"
      case let .composeMessage(name): newID = "compose-\(name)"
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
         entry.accountID == Defaults[.GeneralDefSettings].redditCredentialSelectedID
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

  private var cancellables = Set<AnyCancellable>()

  init(activeTab: TabIdentifier = .posts) {
    let id = UUID()
    self.id = id
    self.activeTab = activeTab
    self.routers = Dictionary(uniqueKeysWithValues: TabIdentifier.allCases.map { ($0, Self.newRouterForTab($0, id)) })
    for (tab, router) in routers {
      observeFeedNavigation(on: router, tab: tab)
    }
  }

  private func observeFeedNavigation(on router: Router, tab: TabIdentifier) {
    router.onPathChanged = { [weak self] in
      self?.cancelPendingShareLinkResolution()
    }
    router.onFeedVisit = { [weak self] feedName, isExplicitSelection in
      self?.recordVisitedFeed(feedName, for: tab, isExplicitSelection: isExplicitSelection)
    }
    router.onFeedCleared = { [weak self] in
      self?.lastVisitedFeedByTab.removeValue(forKey: tab)
    }
    router.onOpen = { dest in
      guard Thread.isMainThread else { return }
      MainActor.assumeIsolated { PostCommentsPrefetch.shared.start(for: dest) }
    }
  }

  private func recordVisitedFeed(_ feedName: String, for tab: TabIdentifier, isExplicitSelection: Bool) {
    guard let accountID = Defaults[.GeneralDefSettings].redditCredentialSelectedID else { return }
    if !isExplicitSelection, lastVisitedFeedByTab[tab]?.accountID != accountID {
      return
    }
    lastVisitedFeedByAccount[accountID] = (tab, feedName)
    lastVisitedFeedByTab[tab] = (accountID, feedName)
    guard Defaults[.BehaviorDefSettings].restoreReadingSession else { return }
    let openPost = ReadingSessionStore.latestPostReference(in: self[tab].fullPath)
    ReadingSessionStore.save(feedName: feedName, accountID: accountID, openPost: openPost)
  }

  func currentFeedName(for accountID: UUID?) -> String? {
    guard let accountID else { return nil }
    return lastVisitedFeedByAccount[accountID]?.feedName
  }

  func currentSessionSnapshot(for accountID: UUID?) -> (feedName: String, openPost: ReadingSessionPostRef?)? {
    guard let accountID, let entry = lastVisitedFeedByAccount[accountID] else { return nil }
    let tabEntry = lastVisitedFeedByTab[entry.tab]
    let openPost: ReadingSessionPostRef? = if tabEntry?.accountID == accountID, tabEntry?.feedName == entry.feedName {
      ReadingSessionStore.latestPostReference(in: self[entry.tab].fullPath)
    } else {
      nil
    }
    return (entry.feedName, openPost)
  }

  func navigateTo(_ tab: TabIdentifier, _ dest: Router.NavDest, _ reset: Bool = true) {
    cancelPendingShareLinkResolution()
    if tab != activeTab {
      switchTab(to: tab)
    }
    if tab == .settings, case .setting = dest {
      self[tab].firstSelected = dest
    } else {
      routers[tab]?.navigateTo(dest, reset)
    }
  }

  func openIncomingFeed(named name: String) {
    let dest = Router.NavDest.reddit(.subFeed(Subreddit(id: name)))
    let router = self[.posts]
    if activeTab == .posts {
      if router.fullPath.last?.isSameFeed(as: dest) == true {
        return
      }
      if router.showsPostBesideFeed, router.feedPanePath.last?.isSameFeed(as: dest) == true {
        return
      }
    } else if router.firstSelected?.isSameFeed(as: dest) == true {
      selectFeed(dest, popToFeed: true)
      return
    }
    navigateTo(.posts, dest, activeTab != .posts)
  }

  func selectFeed(_ dest: Router.NavDest, popToFeed: Bool = false) {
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

  enum CodingKeys: String, CodingKey {
    case id, activeTab, routers
  }

  static func == (lhs: Nav, rhs: Nav) -> Bool {
    lhs.id == rhs.id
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

  @MainActor
  func webLinkTarget(for url: URL, from column: Router.Column?, source: WebLinkSource) -> WebLinkTarget {
    if source != .incoming, Defaults[.BehaviorDefSettings].openLinksInDefaultBrowser {
      return .system(Self.defaultBrowserURL(for: url))
    }
    guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return .system(url) }
    if source == .contentWarning || opensWebPageInApp(from: column) {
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
  private func openWeb(_ url: URL, from column: Router.Column?, source: WebLinkSource = .link) {
    if isImageUrl(url.absoluteString) {
      let viewer = UIHostingController(rootView: ImageView(url: url))
      viewer.overrideUserInterfaceStyle = .dark
      (window ?? UIApplication.shared.firstKeyWindow)?.rootViewController?.present(viewer, animated: true)
    } else {
      openWebFallback(url, from: column, source: source)
    }
  }

  @MainActor
  func openIncoming(_ link: AppURL) {
    switch link {
    case let .reddit(.subreddit(name)):
      openIncomingFeed(named: name)
    case let .reddit(.shareLink(shareURL)):
      resolveShareLink(shareURL, from: nil) { [weak self] resolved in
        guard let self, let link = AppURL(resolved) else { return }
        if case .reddit(.shareLink) = link {
          self.openWebFallback(shareURL, from: nil, source: .incoming)
        } else {
          withAnimation { self.openIncoming(link) }
        }
      }
    case let .reddit(target):
      if let dest = Self.destination(for: target) {
        navigateTo(.posts, dest, activeTab != .posts)
      }
    case let .web(url):
      openWeb(url, from: nil, source: .incoming)
    case let .credential(appID, appSecret):
      if case .editingCredential = presentingSheet {
        return
      }
      var credential = RedditCredentialsManager.shared.credentials.first { $0.apiAppID == appID } ?? .init(apiAppID: appID)
      credential.apiAppSecret = appSecret
      present(.editingCredential(credential))
    case .themeFile:
      break
    }
  }

  @MainActor
  func openWebFallback(_ url: URL, from column: Router.Column?, source: WebLinkSource = .link) {
    switch webLinkTarget(for: url, from: column, source: source) {
    case let .system(target):
      UIApplication.shared.open(target)
    case .webPage:
      withAnimation { to(.web(url), from: column) }
    case .safariView:
      let vc = SFSafariViewController(url: url)
      (window ?? UIApplication.shared.firstKeyWindow)?.rootViewController?.present(vc, animated: true)
    }
  }

  @MainActor
  func resolveShareLink(_ shareURL: URL, from column: Router.Column?, onResolution: (@MainActor (URL) -> Void)? = nil) {
    cancelPendingShareLinkResolution()
    let generation = shareLinkGeneration
    shareLinkTask = Task { @MainActor [weak self] in
      let resolved = await RedditShareLinkResolver.shared.resolve(shareURL)
      guard !Task.isCancelled, let self, self.shareLinkGeneration == generation else { return }
      if let onResolution {
        onResolution(resolved ?? shareURL)
      } else if let resolved, let dest = Self.linkDestination(for: resolved) {
        if self.activeTab == .posts {
          withAnimation { self.to(dest, from: column) }
        } else {
          withAnimation { self.navigateTo(.posts, dest, true) }
        }
      } else {
        self.openWebFallback(shareURL, from: column)
      }
    }
  }

  @MainActor
  func openLink(_ url: URL, from column: Router.Column?) {
    cancelPendingShareLinkResolution()
    switch AppURL(url) {
    case let .reddit(.shareLink(shareURL)):
      resolveShareLink(shareURL, from: column)
    case let .reddit(target):
      guard let dest = Self.destination(for: target) else { return }
      withAnimation {
        if activeTab == .posts {
          to(dest, from: column)
        } else {
          navigateTo(.posts, dest, true)
        }
      }
    case let .web(webURL):
      openWeb(webURL, from: column)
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

  @MainActor
  private func opensWebPageInApp(from column: Router.Column?) -> Bool {
    if Self.opensWebPagesInApp || WebExtensionStore.shared.hasEnabledExtensions {
      return true
    }
    return column != nil && activeTab == .posts && self[.posts].showsPostBesideFeed
  }

  static func linkDestination(for url: URL) -> Router.NavDest? {
    guard case let .reddit(target) = AppURL(url) else { return nil }
    return destination(for: target)
  }

  private static func destination(for target: RedditURLType) -> Router.NavDest? {
    switch target {
    case let .post(postID, subID): .reddit(.post(Post(id: postID, subID: subID)))
    case let .comment(commentID, postID, subID): .reddit(.postHighlighted(Post(id: postID, subID: subID), commentID))
    case let .subreddit(name): .reddit(.subFeed(Subreddit(id: name)))
    case let .user(username): .reddit(.user(User(id: username)))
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
  @Environment(\.navColumn) private var navColumn
  @Environment(\.nav) private var nav

  func body(content: Content) -> some View {
    content.environment(\.openURL, OpenURLAction { url in
      nav.openLink(url, from: navColumn)
      return .handled
    })
  }
}
