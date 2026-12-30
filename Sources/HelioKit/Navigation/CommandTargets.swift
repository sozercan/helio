import SwiftUI

@Observable
final class CommandTargets {
  struct Target {
    enum Kind { case feed, post, subs, search, profile, web }

    var kind: Kind
    var place: NavPlace
    var refresh: (() -> Void)?
    var focusSearch: (() -> Void)?
    var posts: (() -> [Post])?
    var reveal: ((Post) -> Void)?
    var canLoadMore: (() -> Bool)?
    var loadMore: (() async -> Void)?
    var post: Post?
    var reply: (() -> Void)?
    var vote: ((RedditAPI.VoteAction) async -> Bool)?
    var actions: [ScreenAction] = []
  }

  private(set) var targets: [(id: UUID, target: Target)] = []

  @ObservationIgnored var searchFocusPending = false

  private var postsFeed: (id: UUID, target: Target)?

  func revealAction(for post: Post) -> (() -> Void)? {
    guard let feed = postsFeed, targets.contains(where: { $0.id == feed.id }),
          let reveal = feed.target.reveal, feed.target.posts?().contains(where: { $0.identity == post.identity }) == true else { return nil }
    return { reveal(post) }
  }

  func register(_ target: Target) -> UUID {
    let id = UUID()
    targets.append((id, target))
    if target.kind == .feed, target.place == .posts(.feed), target.posts != nil {
      postsFeed = (id, target)
    }
    return id
  }

  func update(_ id: UUID, to target: Target) {
    guard let index = targets.firstIndex(where: { $0.id == id }) else { return }
    targets[index].target = target
    if postsFeed?.id == id {
      postsFeed = (id, target)
    }
  }

  func unregister(_ id: UUID) {
    targets.removeAll { $0.id == id }
  }

  func forgetPostsFeed(_ id: UUID) {
    if postsFeed?.id == id {
      postsFeed = nil
    }
  }

  func takeSearchFocusRequest() -> Bool {
    defer { searchFocusPending = false }
    return searchFocusPending
  }

  private var refreshTarget: Target? {
    targets.last { $0.target.refresh != nil }?.target
  }

  var canRefresh: Bool {
    refreshTarget != nil
  }

  func refresh() {
    refreshTarget?.refresh?()
  }

  @MainActor
  func canFind() -> Bool {
    canFind(credential: RedditCredentialsManager.shared.selectedCredential)
  }

  func canFind(credential: RedditCredential?) -> Bool {
    if targets.contains(where: { $0.target.focusSearch != nil }) {
      return true
    }
    return credential?.isSignedIn == true
  }

  func find(nav: Nav) {
    if let focus = targets.last(where: { $0.target.focusSearch != nil })?.target.focusSearch {
      focus()
    } else {
      searchFocusPending = true
      nav[.search].fullPath = []
      nav.activeTab = .search
    }
  }

  var openPost: Target? {
    targets.last { $0.target.kind == .post && $0.target.post != nil }?.target
  }

  func actions(at place: NavPlace) -> [ScreenAction] {
    targets.last { $0.target.place == place && !$0.target.actions.isEmpty }?.target.actions ?? []
  }

  func action(_ id: ScreenAction.ID) -> ScreenAction? {
    for (_, target) in targets.reversed() {
      if let action = target.actions.first(where: { $0.id == id }) {
        return action
      }
    }
    return nil
  }

  func canOpenAdjacentPost(_ offset: Int, nav: Nav) -> Bool {
    nav.activeTab == .posts && canOpenAdjacentPost(offset, in: nav[.posts])
  }

  func canOpenAdjacentPost(_ offset: Int, in router: Router) -> Bool {
    adjacentPost(offset, in: router) != nil || needsNextPage(offset, in: router)
  }

  func adjacentPost(_ offset: Int, in router: Router) -> Post? {
    guard let id = Self.feedPostID(in: router), let posts = postsFeed?.target.posts?() else { return nil }
    return Self.post(offset, from: id, in: posts)
  }

  private func needsNextPage(_ offset: Int, in router: Router) -> Bool {
    guard offset > 0, let feed = postsFeed?.target, feed.canLoadMore?() == true, let id = Self.feedPostID(in: router),
          let posts = feed.posts?(), let index = posts.firstIndex(where: { $0.id == id }) else { return false }
    return index + offset >= posts.count
  }

  @discardableResult
  func openAdjacentPost(_ offset: Int, nav: Nav) -> Task<Void, Never>? {
    guard canOpenAdjacentPost(offset, nav: nav) else { return nil }
    return openAdjacentPost(offset, in: nav[.posts]) { nav.activeTab == .posts && !nav.cover.blocksCommands }
  }

  @discardableResult
  func openAdjacentPost(_ offset: Int, in router: Router, stillShown: @escaping () -> Bool = { true }) -> Task<Void, Never>? {
    guard adjacentPost(offset, in: router) == nil else {
      openLoadedPost(offset, in: router)
      return nil
    }
    guard needsNextPage(offset, in: router), let feed = postsFeed, let loadMore = feed.target.loadMore else { return nil }
    let path = router.fullPath
    return Task { @MainActor in
      for _ in 0 ..< Self.maxPagesPerStep {
        await loadMore()
        guard stillShown(), postsFeed?.id == feed.id, router.fullPath == path else { return }
        if adjacentPost(offset, in: router) != nil {
          openLoadedPost(offset, in: router)
          return
        }
        guard let id = Self.feedPostID(in: router), feed.target.posts?().contains(where: { $0.id == id }) == true,
              feed.target.canLoadMore?() == true else { return }
      }
    }
  }

  static let maxPagesPerStep = 3

  private func openLoadedPost(_ offset: Int, in router: Router) {
    guard let post = adjacentPost(offset, in: router) else { return }
    router.openAdjacentPost(.post(post))
    if let feed = postsFeed, targets.contains(where: { $0.id == feed.id }) {
      feed.target.reveal?(post)
    }
  }

  static func feedPostID(in router: Router) -> String? {
    if router.usesDuoPanes, router.paneRootIndex != nil {
      return nil
    }
    guard !router.foldedIntoFeed, !router.pinsPost,
          let feedTop = router.feedPath.last ?? router.fullPath.first, listsPosts(feedTop.route), let post = router.postColumn.first?.route.post,
          router.showsPostBesideFeed || router.postPath.isEmpty else { return nil }
    return post.id.bareID
  }

  private static func listsPosts(_ route: Route) -> Bool {
    if case .user = route {
      return true
    }
    return route.isFeed
  }

  static func post(_ offset: Int, from id: String, in posts: [Post]) -> Post? {
    guard let index = posts.firstIndex(where: { $0.id == id }) else { return nil }
    let target = index + offset
    return posts.indices.contains(target) ? posts[target] : nil
  }
}

private final class CommandTargetLifetime {
  var registration: UUID?
  weak var targets: CommandTargets?

  deinit {
    guard let registration, let targets else { return }
    Task { @MainActor in targets.forgetPostsFeed(registration) }
  }
}

private struct CommandTargetModifier<Key: Equatable>: ViewModifier {
  var target: CommandTargets.Target?
  var key: Key
  @Environment(\.commandTargets) private var targets
  @State private var registration: UUID?
  @State private var lifetime = CommandTargetLifetime()

  func body(content: Content) -> some View {
    content
      .onAppear {
        guard registration == nil, let target else { return }
        registration = targets.register(target)
        lifetime.registration = registration
        lifetime.targets = targets
      }
      .onChange(of: key) {
        if let registration, let target {
          targets.update(registration, to: target)
        }
      }
      .onDisappear {
        if let registration {
          targets.unregister(registration)
        }
        registration = nil
      }
      .onChange(of: target?.actions ?? []) {
        if let registration, let target {
          targets.update(registration, to: target)
        }
      }
  }
}

extension View {
  func commandTarget(_ target: CommandTargets.Target?) -> some View {
    modifier(CommandTargetModifier(target: target, key: 0))
  }

  func commandTarget(_ target: CommandTargets.Target?, updatingWith key: some Equatable) -> some View {
    modifier(CommandTargetModifier(target: target, key: key))
  }
}
