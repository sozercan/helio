import Defaults
import Nuke
import SwiftUI

@MainActor
@Observable
final class FeedItemsManager {
  struct FetchContext {
    let limit: Int
    let credential: RedditCredential
    let surface: PostSurface
    var visibility = PostVisibility()
    var opensFeed = false
  }

  typealias ItemsFetchFn = @MainActor (_ lastElementId: String?, _ sorting: SubListingSortOption?, _ search: FeedQuery?, _ searchSort: SearchSort, _ context: FetchContext) async -> PageResult<RedditEntityType>

  enum Load { case reload, page }

  enum DisplayMode: Equatable {
    case loading, empty, items, endOfFeed, onlyHiddenPosts, error(Load, RequestFailure)

    var isError: Bool {
      failedLoad != nil
    }

    var failedLoad: Load? {
      if case let .error(load, _) = self {
        return load
      }
      return nil
    }
  }

  private struct Fetch {
    let id: UUID
    let load: Load
    let task: Task<Void, Never>
  }

  @ObservationIgnored private var current: Fetch?
  @ObservationIgnored private var rateLimitRetryTask: Task<Void, Never>?
  @ObservationIgnored private var loadMoreHeldBack = false
  @ObservationIgnored private var returnsBeforeLoad = 0
  @ObservationIgnored private var listQuery: Query?

  struct Query: Equatable {
    let sorting: SubListingSortOption?
    let search: FeedQuery?
    let searchSort: SearchSort
  }

  var query: Query {
    let search = FeedQuery(text: searchQuery.debounced, flair: selectedFilter?.text)
    return search.isEmpty
      ? Query(sorting: sorting, search: nil, searchSort: .relevance(.all))
      : Query(sorting: sorting, search: search, searchSort: searchSort)
  }

  var searchSort: SearchSort {
    get {
      if let chosenSearchSort {
        return chosenSearchSort
      }
      if searchQuery.debounced.isEmpty, let sorting {
        return SearchSort(closestTo: sorting)
      }
      return defaultSearchSort()
    }
    set { chosenSearchSort = newValue }
  }

  private struct Request {
    let query: Query
    let chunkSize: Int
    let credential: RedditCredential
    let opensFeed: Bool
    var authorization: RedditCredential.AuthorizationID? {
      credential.authorizationID
    }
  }

  @ObservationIgnored private(set) var initialLoadStarted = false
  private(set) var displayMode: DisplayMode = .loading
  private(set) var isLoadingMore = false
  private(set) var redditSentNothing = false
  private(set) var entities: [RedditEntityType] = [] {
    didSet { indexByID = Dictionary(entities.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first }) }
  }

  @ObservationIgnored private var indexByID: [String: Int] = [:]
  private var loadedEntitiesIds: Set<String> = []
  private(set) var lastElementId: String?
  var sorting: SubListingSortOption?
  private var chosenSearchSort: SearchSort?
  private let defaultSearchSort: @MainActor () -> SearchSort

  var searchQuery = Debouncer("")
  var selectedFilter: ShallowCachedFilter?

  var chunkSize: Int
  @ObservationIgnored var surface: PostSurface
  @ObservationIgnored private var fetchFn: ItemsFetchFn
  private let currentCredential: @MainActor () -> RedditCredential?
  private let rateLimitedUntil: @MainActor (RedditCredential, _ host: String) -> Date?
  private let hasEarlyPage: @MainActor (_ sorting: SubListingSortOption?, _ limit: Int, RedditCredential) -> Bool
  private let sleepUntil: @Sendable (Date) async -> Void
  private let connectionReturns: @MainActor () -> Int
  private(set) var account: ScreenAccount?
  private let prefetchRange = 2
  @ObservationIgnored lazy var prefetcher = ImagePrefetcher(pipeline: ImagePipeline.shared, destination: .memoryCache, maxConcurrentRequestCount: 10)
  private let prefetches = FeedImagePrefetches()
  private let hideReadPosts: Bool
  private let hideFilteredSubreddits: Bool
  private let filteredSubreddits: @MainActor () -> Set<SubredditName>
  private let hideFilteredContent: Bool
  private let contentFilter: @MainActor () -> ContentFilter
  private let hiddenContent: @MainActor () -> HiddenContent.Snapshot
  @ObservationIgnored private var moderationApplies: @MainActor () -> Bool
  @ObservationIgnored private var hidesUnhidden: @MainActor () -> Bool
  @ObservationIgnored private var includesHiddenPosts: @MainActor () -> Bool
  private let maxHiddenPagesInARow = 5

  init(
    sorting: SubListingSortOption?,
    hideReadPosts: Bool = false,
    hideFilteredSubreddits: Bool = false,
    filteredSubreddits: @escaping @MainActor () -> Set<SubredditName> = { UserCollectionsStore.shared.filteredSubredditNames },
    hideFilteredContent: Bool = false,
    contentFilter: @escaping @MainActor () -> ContentFilter = { ContentFilter(CachedDefaults[.ContentFilterDefSettings]) },
    hiddenContent: @escaping @MainActor () -> HiddenContent.Snapshot = { HiddenContent.shared.snapshot },
    moderationApplies: @escaping @MainActor () -> Bool = { true },
    hidesUnhidden: @escaping @MainActor () -> Bool = { false },
    includesHiddenPosts: @escaping @MainActor () -> Bool = { false },
    surface: PostSurface = PostSurface(window: .current),
    defaultSearchSort: @escaping @MainActor () -> SearchSort = { CachedDefaults[.SubredditFeedDefSettings].preferredSearchSort },
    currentCredential: @escaping @MainActor () -> RedditCredential? = { RedditCredentialsManager.shared.selectedCredential },
    rateLimitedUntil: @escaping @MainActor (RedditCredential, _ host: String) -> Date? = { credential, host in
      RedditRateLimit.shared.limitedUntil(account: credential.id, authorization: credential.authorizationID, host: host)
    },
    hasEarlyPage: @escaping @MainActor (_ sorting: SubListingSortOption?, _ limit: Int, RedditCredential) -> Bool = { _, _, _ in false },
    sleepUntil: @escaping @Sendable (Date) async -> Void = { date in
      let delay = date.timeIntervalSinceNow
      guard delay > 0 else { return }
      try? await Task.sleep(for: .seconds(delay))
    },
    connectionReturns: @escaping @MainActor () -> Int = { ConnectionWatch.shared.returns },
    fetchFn: @escaping ItemsFetchFn,
  ) {
    self.sorting = sorting
    self.hideReadPosts = hideReadPosts
    self.hideFilteredSubreddits = hideFilteredSubreddits
    self.filteredSubreddits = filteredSubreddits
    self.hideFilteredContent = hideFilteredContent
    self.contentFilter = contentFilter
    self.hiddenContent = hiddenContent
    self.moderationApplies = moderationApplies
    self.hidesUnhidden = hidesUnhidden
    self.includesHiddenPosts = includesHiddenPosts
    self.surface = surface
    self.defaultSearchSort = defaultSearchSort
    self.fetchFn = fetchFn
    self.currentCredential = currentCredential
    self.rateLimitedUntil = rateLimitedUntil
    self.hasEarlyPage = hasEarlyPage
    self.sleepUntil = sleepUntil
    self.connectionReturns = connectionReturns
    self.chunkSize = Defaults[.SubredditFeedDefSettings].chunkLoadSize
  }

  deinit {
    rateLimitRetryTask?.cancel()
  }

  func selectSort(_ sort: SubListingSortOption, for feed: Feed?) {
    sorting = sort
    guard let feed, Defaults[.SubredditFeedDefSettings].remembersSort(for: feed) else { return }
    Defaults[.SubredditFeedDefSettings].subredditSorts[feed] = sort
  }

  func discardResults() {
    current?.task.cancel()
    current = nil
    rateLimitRetryTask?.cancel()
    rateLimitRetryTask = nil
    isLoadingMore = false
    initialLoadStarted = false
    loadMoreHeldBack = false
    listQuery = nil
    entities = []
    loadedEntitiesIds = []
    lastElementId = nil
    redditSentNothing = false
    displayMode = .loading
  }

  func loadIfNeeded() async {
    guard !initialLoadStarted, !Task.isCancelled else { return }
    await startFetch(.reload, opensFeed: true)?.value
  }

  func reload(clearItems: Bool = false) async {
    guard !Task.isCancelled else { return }
    await startFetch(.reload, clearItems: clearItems)?.value
  }

  var canLoadMore: Bool {
    lastElementId != nil && (displayMode == .items || displayMode == .onlyHiddenPosts)
  }

  func loadMore() async {
    guard !Task.isCancelled else { return }
    await startFetch(.page)?.value
  }

  func retry() async {
    guard !Task.isCancelled, let load = displayMode.failedLoad else { return }
    await startFetch(load)?.value
  }

  func retryByItself() async {
    guard !Task.isCancelled, canRetryByItself, let load = displayMode.failedLoad else { return }
    await startFetch(load, byItself: true)?.value
  }

  var canRetryByItself: Bool {
    guard case let .error(load, failure) = displayMode, failure.isLostConnection, load == .page || entities.isEmpty,
          connectionReturns() > returnsBeforeLoad,
          let credential = currentCredential(), credential.authorizationID == account?.authorization else { return false }
    return credential.hasUsableToken
  }

  private func heldUntil(_ credential: RedditCredential, opensFeed: Bool) -> Date? {
    if opensFeed, query.search == nil, hasEarlyPage(query.sorting, chunkSize, credential) {
      return nil
    }
    return rateLimitedUntil(credential, RedditRateLimit.apiHost)
  }

  private func startFetch(_ requested: Load, clearItems: Bool = false, opensFeed: Bool = false, byItself: Bool = false) -> Task<Void, Never>? {
    let credential = currentCredential()
    let currentAuthorization = credential?.authorizationID
    let accountChanged = initialLoadStarted && account?.authorization != currentAuthorization
    let load: Load = accountChanged ? .reload : requested
    switch load {
    case .page:
      if let current {
        if current.load == .reload, !entities.isEmpty {
          loadMoreHeldBack = true
        }
        return current.task
      }
      if displayMode.failedLoad == .reload {
        loadMoreHeldBack = loadMoreHeldBack || !entities.isEmpty
        return nil
      }
      guard canLoadMore || (displayMode.failedLoad == .page && lastElementId != nil) else { return nil }
    case .reload:
      if clearItems || accountChanged {
        discardResults()
      } else if current?.load == .page {
        loadMoreHeldBack = true
      }
      current?.task.cancel()
      current = nil
    }

    rateLimitRetryTask?.cancel()
    rateLimitRetryTask = nil
    initialLoadStarted = true
    returnsBeforeLoad = connectionReturns()
    if account != ScreenAccount(credential) {
      account = ScreenAccount(credential)
    }
    let resetAt = credential.flatMap { heldUntil($0, opensFeed: opensFeed) }
    guard let credential, resetAt == nil else {
      isLoadingMore = false
      withAnimation { displayMode = .error(load, resetAt.map { .rateLimited(until: $0) } ?? .notSignedIn) }
      if let resetAt {
        scheduleRateLimitRetry(until: resetAt, authorization: currentAuthorization, byItself: byItself)
      }
      return nil
    }

    let paging = load == .page
    isLoadingMore = paging
    withAnimation { displayMode = paging || !entities.isEmpty ? .items : .loading }
    let requestID = UUID()
    let request = Request(query: paging ? listQuery ?? query : query, chunkSize: chunkSize, credential: credential, opensFeed: opensFeed)
    let after = paging ? lastElementId : nil
    let task = Task {
      await fetchPage(after: after, hiddenPagesInARow: 0, request: request, requestID: requestID)
      guard current?.id == requestID else { return }
      current = nil
      isLoadingMore = false
      if case let .error(_, .rateLimited(until: resetAt?)) = displayMode {
        scheduleRateLimitRetry(until: resetAt, authorization: request.authorization, byItself: byItself)
      } else if !paging, !displayMode.isError {
        let resumePaging = loadMoreHeldBack
        loadMoreHeldBack = false
        if resumePaging, displayMode == .items, currentCredential()?.authorizationID == request.authorization, !Task.isCancelled {
          await startFetch(.page, byItself: byItself)?.value
        }
      }
    }
    current = Fetch(id: requestID, load: load, task: task)
    return task
  }

  private func fetchPage(after cursor: String?, hiddenPagesInARow: Int, request: Request, requestID: UUID) async {
    func isCurrent() -> Bool {
      current?.id == requestID && !Task.isCancelled && currentCredential()?.authorizationID == request.authorization
    }
    guard isCurrent() else { return }
    let visibility = currentVisibility()
    let query = request.query
    let context = FetchContext(limit: request.chunkSize, credential: request.credential, surface: surface, visibility: visibility, opensFeed: request.opensFeed && cursor == nil)
    let result = await fetchFn(cursor, query.sorting, query.search, query.searchSort, context)
    guard isCurrent() else { return }
    let page: Page<RedditEntityType>
    switch result {
    case let .success(fetched):
      page = fetched
    case let .failure(failure):
      withAnimation { displayMode = .error(cursor == nil ? .reload : .page, failure) }
      return
    }

    let fetchedEntities = page.items
    let after = page.after
    let leftOut = page.leftOut + page.skipped
    let reachedEnd = after == nil || (fetchedEntities.isEmpty && leftOut == 0)
    let shownEntities = withoutHiddenPosts(fetchedEntities)
    let currentTheme = InMemoryTheme.shared.currentTheme
    for case let .post(post) in shownEntities {
      post.relayout(on: surface, theme: currentTheme)
    }
    let onlyHiddenPosts = shownEntities.isEmpty && (!fetchedEntities.isEmpty || leftOut > 0) && !reachedEnd
    let skipPage = onlyHiddenPosts && hiddenPagesInARow < maxHiddenPagesInARow

    if cursor == nil {
      listQuery = request.query
      loadedEntitiesIds = []
    }
    let unique = shownEntities.filter { loadedEntitiesIds.insert($0.id).inserted }
    entities = cursor == nil ? unique : entities + unique
    lastElementId = after
    redditSentNothing = fetchedEntities.isEmpty && leftOut == 0 && (cursor == nil || redditSentNothing)
    if reachedEnd {
      displayMode = entities.isEmpty ? .empty : .endOfFeed
    } else {
      displayMode = onlyHiddenPosts && !skipPage ? .onlyHiddenPosts : .items
    }

    if skipPage {
      isLoadingMore = true
      await fetchPage(after: after, hiddenPagesInARow: hiddenPagesInARow + 1, request: request, requestID: requestID)
    }
  }

  private func scheduleRateLimitRetry(until resetAt: Date, authorization: RedditCredential.AuthorizationID?, byItself: Bool) {
    rateLimitRetryTask?.cancel()
    guard !byItself else { return }
    let sleepUntil = sleepUntil
    rateLimitRetryTask = Task { @MainActor [weak self] in
      await sleepUntil(resetAt)
      guard let self, !Task.isCancelled else { return }
      self.rateLimitRetryTask = nil
      guard self.displayMode.isError, self.current == nil, self.currentCredential()?.authorizationID == authorization else { return }
      await self.retry()
    }
  }

  private func currentVisibility() -> PostVisibility {
    let snapshot = moderationApplies() || hidesUnhidden() ? hiddenContent() : HiddenContent.Snapshot()
    var hidden = moderationApplies() ? snapshot : HiddenContent.Snapshot()
    if includesHiddenPosts() {
      hidden.postIDs = []
    }
    if hidesUnhidden() {
      hidden.postIDs.formUnion(snapshot.unhiddenIDs)
    }
    return PostVisibility(filteredSubreddits: hideFilteredSubreddits ? filteredSubreddits() : [], content: hideFilteredContent ? contentFilter() : .none, hiddenPostIDs: hidden.postIDs, blockedAuthors: hidden.authors)
  }

  private func withoutHiddenPosts(_ entities: [RedditEntityType], includingRead: Bool = true) -> [RedditEntityType] {
    let hidesRead = includingRead && hideReadPosts && CachedDefaults[.PostLinkDefSettings].hideOnRead
    let visibility = currentVisibility()
    guard hidesRead || !visibility.isEmpty else { return entities }
    return entities.filter { entity in
      if case let .subreddit(subreddit) = entity, let data = subreddit.data {
        return !visibility.hides(data)
      }
      guard case let .post(post) = entity, let data = post.data else { return true }
      if hidesRead, post.isRead {
        return false
      }
      return !visibility.hides(data)
    }
  }

  func dropFilteredPosts() async {
    let remaining = withoutHiddenPosts(entities, includingRead: false)
    guard remaining.count != entities.count else { return }
    withAnimation { entities = remaining }
    guard remaining.isEmpty, current == nil else { return }
    if canLoadMore {
      await loadMore()
    } else if displayMode == .endOfFeed || displayMode == .items {
      withAnimation { displayMode = .empty }
    }
  }

  func elementAppeared(entity: RedditEntityType) {
    guard let index = indexByID[entity.id] else { return }
    if !entities.isEmpty, index >= entities.count - 7 {
      if current?.load == .reload {
        loadMoreHeldBack = true
      } else if displayMode == .items, current == nil {
        _ = startFetch(.page)
      }
    }
  }

  func imageRequests(near id: String) -> [ImageRequest] {
    guard let index = indexByID[id], entities.indices.contains(index) else { return [] }

    let start = max(0, index - prefetchRange)
    let end = min(entities.count, index + prefetchRange + 1)
    return Self.imageRequests(in: entities[start ..< end])
  }

  func prefetchImages(_ requests: [ImageRequest]) -> FeedImagePrefetches.Window? {
    guard !requests.isEmpty else { return nil }
    prefetcher.startPrefetching(with: requests)
    return prefetches.record(requests, stop: prefetcher.stopPrefetching(with:))
  }

  @ObservationIgnored private var shownRowIDs: [String: Int] = [:]
  @ObservationIgnored private(set) var scrollAnchorID: String?
  var revealRequest: FeedRevealRequest?

  func replaceFetch(_ fetchFn: @escaping ItemsFetchFn, moderationApplies: (@MainActor () -> Bool)? = nil, hidesUnhidden: (@MainActor () -> Bool)? = nil) {
    self.fetchFn = fetchFn
    if let moderationApplies {
      self.moderationApplies = moderationApplies
    }
    if let hidesUnhidden {
      self.hidesUnhidden = hidesUnhidden
    }
  }

  func changeSource(to fetchFn: @escaping ItemsFetchFn, moderationApplies: @escaping @MainActor () -> Bool, hidesUnhidden: @escaping @MainActor () -> Bool) {
    discardResults()
    replaceFetch(fetchFn, moderationApplies: moderationApplies, hidesUnhidden: hidesUnhidden)
  }

  func rowShown(_ id: String) {
    shownRowIDs[id, default: 0] += 1
  }

  func rowHidden(_ id: String) {
    if let count = shownRowIDs[id], count > 1 {
      shownRowIDs[id] = count - 1
    } else {
      shownRowIDs[id] = nil
    }
  }

  func saveScrollAnchor() {
    let top = shownRowIDs.keys.compactMap { id in indexByID[id].map { (id, $0) } }.min { $0.1 < $1.1 }
    scrollAnchorID = top.flatMap { $0.1 == 0 ? nil : $0.0 }
  }

  static func imageRequests(in entities: some Sequence<RedditEntityType>) -> [ImageRequest] {
    var requests: [ImageRequest] = []
    for case let .post(post) in entities {
      guard let data = post.helioData else { continue }
      if let avatar = data.avatarImageRequest {
        requests.append(avatar)
      }
      switch data.extractedMedia?.shown {
      case let .imgs(images):
        let thumbnails = ImageMediaPost.thumbnails(in: images, compact: data.layoutCompact ?? false)
        requests.append(contentsOf: thumbnails.compactMap(\.prefetchRequest))
      case let .link(link):
        if let image = link.imageReq {
          requests.append(image)
        }
      case let .yt(video): requests.append(video.thumbnailRequest)
      default: break
      }
    }
    return requests
  }
}

@MainActor
final class FeedImagePrefetches {
  @MainActor
  final class Window {
    private var release: (() -> Void)?

    fileprivate init(release: @escaping () -> Void) {
      self.release = release
    }

    func cancel() {
      release?()
      release = nil
    }

    isolated deinit { cancel() }
  }

  private var owners: [ImageCacheKey: Int] = [:]

  func record(_ requests: [ImageRequest], stop: @escaping ([ImageRequest]) -> Void) -> Window {
    for request in requests {
      owners[ImageCacheKey(request: request), default: 0] += 1
    }
    return Window {
      let unused = requests.filter { request in
        let key = ImageCacheKey(request: request)
        if let count = self.owners[key], count > 1 {
          self.owners[key] = count - 1
          return false
        }
        self.owners[key] = nil
        return true
      }
      if !unused.isEmpty {
        stop(unused)
      }
    }
  }
}
