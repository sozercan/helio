import Defaults
import Nuke
import SwiftUI

@MainActor
@Observable
class FeedItemsManager<S> {
  struct FetchContext {
    let limit: Int
    let credential: RedditCredential
    let contentWidth: Double
    var visibility = PostVisibility()
  }

  typealias ItemsFetchFn = @MainActor (_ lastElementId: String?, _ sorting: S?, _ searchQuery: String?, _ flair: String?, _ context: FetchContext) async -> (entities: [RedditEntityType]?, after: String?)?

  enum DisplayMode: String { case loading, empty, items, endOfFeed, error, onlyHiddenPosts }

  @ObservationIgnored private var currentTask: Task<Void, Never>?
  @ObservationIgnored private var rateLimitRetryTask: Task<Void, Never>?
  @ObservationIgnored private var currentRequestID: UUID?
  @ObservationIgnored private var currentTaskIsReload = false
  @ObservationIgnored private var loadMoreHeldBack = false
  @ObservationIgnored private var listRequest: Request?

  private struct Request {
    let sorting: S?
    let searchQuery: String?
    let flair: String?
    let chunkSize: Int
    let credential: RedditCredential?
    var authorization: RedditCredential.AuthorizationID? {
      credential?.authorizationID
    }
  }

  @ObservationIgnored private(set) var initialLoadStarted = false
  private(set) var displayMode: DisplayMode = .loading
  private(set) var isLoadingMore = false
  @ObservationIgnored private var failedLoadingMore = false
  private(set) var entities: [RedditEntityType] = [] {
    didSet { indexByID = Dictionary(entities.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first }) }
  }

  @ObservationIgnored private var indexByID: [String: Int] = [:]
  private var loadedEntitiesIds: Set<String> = []
  private(set) var lastElementId: String?
  var sorting: S?

  var searchQuery = Debouncer("")
  var selectedFilter: ShallowCachedFilter?

  var chunkSize: Int
  @ObservationIgnored var contentWidth: Double
  @ObservationIgnored var windowHeight: Double = 0
  @ObservationIgnored private var fetchFn: ItemsFetchFn
  private let currentCredential: @MainActor () -> RedditCredential?
  private let rateLimitedUntil: @MainActor (RedditCredential, _ host: String?) -> Date?
  private let sleepUntil: @Sendable (Date) async -> Void
  @ObservationIgnored private var authorization: RedditCredential.AuthorizationID?
  private let prefetchRange = 2
  private let hideReadPosts: Bool
  private let hideFilteredSubreddits: Bool
  private let filteredSubreddits: @MainActor () -> Set<String>
  private let hideFilteredContent: Bool
  private let contentFilter: @MainActor () -> ContentFilter
  private let hiddenContent: @MainActor () -> HiddenContent.Snapshot
  @ObservationIgnored private var moderationApplies: @MainActor () -> Bool
  @ObservationIgnored private var hidesUnhidden: @MainActor () -> Bool
  @ObservationIgnored private var includesHiddenPosts: @MainActor () -> Bool
  private let maxHiddenPagesInARow = 5

  init(
    sorting: S?,
    hideReadPosts: Bool = false,
    hideFilteredSubreddits: Bool = false,
    filteredSubreddits: @escaping @MainActor () -> Set<String> = { UserCollectionsStore.shared.filteredSubredditKeys },
    hideFilteredContent: Bool = false,
    contentFilter: @escaping @MainActor () -> ContentFilter = { ContentFilter(CachedDefaults[.ContentFilterDefSettings]) },
    hiddenContent: @escaping @MainActor () -> HiddenContent.Snapshot = { HiddenContent.shared.snapshot },
    moderationApplies: @escaping @MainActor () -> Bool = { true },
    hidesUnhidden: @escaping @MainActor () -> Bool = { false },
    includesHiddenPosts: @escaping @MainActor () -> Bool = { false },
    contentWidth: Double = .screenW,
    currentCredential: @escaping @MainActor () -> RedditCredential? = { RedditCredentialsManager.shared.selectedCredential },
    rateLimitedUntil: @escaping @MainActor (RedditCredential, _ host: String?) -> Date? = { credential, host in
      RedditRateLimit.shared.limitedUntil(account: credential.id, authorization: credential.authorizationID, host: host)
    },
    sleepUntil: @escaping @Sendable (Date) async -> Void = { date in
      let delay = date.timeIntervalSinceNow
      guard delay > 0 else { return }
      try? await Task.sleep(for: .seconds(delay))
    },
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
    self.contentWidth = contentWidth
    self.fetchFn = fetchFn
    self.currentCredential = currentCredential
    self.rateLimitedUntil = rateLimitedUntil
    self.sleepUntil = sleepUntil
    self.chunkSize = Defaults[.SubredditFeedDefSettings].chunkLoadSize
  }

  deinit {
    rateLimitRetryTask?.cancel()
  }

  func loadIfNeeded() async {
    guard !initialLoadStarted else { return }
    await reload()
  }

  func reload(clearItems: Bool = false) async {
    guard !Task.isCancelled else { return }
    await startFetch(loadingMore: false, clearItems: clearItems)?.value
  }

  var canLoadMore: Bool {
    lastElementId != nil && (displayMode == .items || displayMode == .onlyHiddenPosts)
  }

  func loadMore() async {
    await fetchCaller(loadingMore: true)
  }

  func retry() async {
    await fetchCaller(loadingMore: failedLoadingMore)
  }

  private func fetchCaller(loadingMore: Bool) async {
    guard !Task.isCancelled else { return }
    await startFetch(loadingMore: loadingMore)?.value
  }

  private func startFetch(loadingMore: Bool, clearItems: Bool = false) -> Task<Void, Never>? {
    let credential = currentCredential()
    let currentAuthorization = credential?.authorizationID
    let accountChanged = initialLoadStarted && authorization != currentAuthorization
    let paging = loadingMore && !accountChanged
    if paging {
      if let currentTask {
        if currentTaskIsReload, !entities.isEmpty {
          loadMoreHeldBack = true
        }
        return currentTask
      }
      guard lastElementId != nil, displayMode == .items || displayMode == .onlyHiddenPosts || displayMode == .error else { return nil }
      guard !(displayMode == .error && !failedLoadingMore) else {
        loadMoreHeldBack = loadMoreHeldBack || !entities.isEmpty
        return nil
      }
      if let credential, let resetAt = rateLimitedUntil(credential, RedditRateLimit.apiHost) {
        holdRateLimitedFetch(paging: true, clearList: false, resetAt: resetAt, authorization: currentAuthorization)
        return nil
      }
    } else {
      if clearItems || accountChanged {
        loadMoreHeldBack = false
        listRequest = nil
      } else if currentTask != nil, !currentTaskIsReload {
        loadMoreHeldBack = true
      }
      currentTask?.cancel()
      if let credential, let resetAt = rateLimitedUntil(credential, RedditRateLimit.apiHost) {
        holdRateLimitedFetch(paging: false, clearList: clearItems || accountChanged, resetAt: resetAt, authorization: currentAuthorization)
        return nil
      }
    }

    rateLimitRetryTask?.cancel()
    rateLimitRetryTask = nil

    initialLoadStarted = true
    isLoadingMore = paging
    if clearItems || accountChanged {
      entities = []
      loadedEntitiesIds = []
      lastElementId = nil
    }
    withAnimation { displayMode = paging || !entities.isEmpty ? .items : .loading }
    let requestID = UUID()
    currentRequestID = requestID
    let request = if paging, let listRequest {
      Request(sorting: listRequest.sorting, searchQuery: listRequest.searchQuery, flair: listRequest.flair, chunkSize: chunkSize, credential: credential)
    } else {
      Request(
        sorting: sorting,
        searchQuery: selectedFilter?.type == .custom ? selectedFilter?.text : searchQuery.debounced.isEmpty ? nil : searchQuery.debounced,
        flair: selectedFilter?.type != .custom ? selectedFilter?.text : nil,
        chunkSize: chunkSize,
        credential: credential,
      )
    }
    authorization = currentAuthorization
    let after = paging ? lastElementId : nil
    let task = Task {
      await self.fetchPage(loadingMore: paging, after: after, hiddenPagesInARow: 0, request: request, requestID: requestID)
      if self.currentRequestID == requestID {
        self.currentTask = nil
        self.currentRequestID = nil
        self.currentTaskIsReload = false
        self.isLoadingMore = false
        if self.displayMode == .error, let credential = request.credential, let resetAt = self.rateLimitedUntil(credential, nil) {
          self.scheduleRateLimitRetry(until: resetAt, authorization: request.authorization)
        } else if !paging, self.displayMode != .error {
          let resumePaging = self.loadMoreHeldBack
          self.loadMoreHeldBack = false
          if resumePaging, self.displayMode == .items, self.currentCredential()?.authorizationID == request.authorization, !Task.isCancelled {
            await self.startFetch(loadingMore: true)?.value
          }
        }
      }
    }
    currentTaskIsReload = !paging
    currentTask = task
    return task
  }

  private func fetchPage(loadingMore: Bool, after lastElementId: String?, hiddenPagesInARow: Int, request: Request, requestID: UUID) async {
    guard currentRequestID == requestID, !Task.isCancelled, currentCredential()?.authorizationID == request.authorization else { return }
    guard let credential = request.credential else {
      failedLoadingMore = loadingMore
      withAnimation { displayMode = .error }
      return
    }
    let visibility = currentVisibility()
    let result = await fetchFn(lastElementId, request.sorting, request.searchQuery, request.flair, FetchContext(limit: request.chunkSize, credential: credential, contentWidth: contentWidth, visibility: visibility))
    guard currentRequestID == requestID, !Task.isCancelled, currentCredential()?.authorizationID == request.authorization else { return }
    guard let (fetchedEntities, after) = result, let fetchedEntities else {
      failedLoadingMore = loadingMore
      withAnimation { displayMode = .error }
      return
    }

    let hiddenBeforeInit = visibility.tally.count
    let reachedEnd = after == nil || (fetchedEntities.isEmpty && hiddenBeforeInit == 0)
    let shownEntities = withoutHiddenPosts(fetchedEntities)
    let currentWidth = contentWidth
    if currentWidth > 0 {
      let currentTheme = InMemoryTheme.shared.currentTheme
      let currentHeight = windowHeight > 0 ? windowHeight : .screenH
      for case let .post(post) in shownEntities {
        post.relayout(contentWidth: currentWidth, theme: currentTheme, windowHeight: currentHeight)
      }
    }
    let onlyHiddenPosts = shownEntities.isEmpty && (!fetchedEntities.isEmpty || hiddenBeforeInit > 0) && !reachedEnd
    let skipPage = onlyHiddenPosts && hiddenPagesInARow < maxHiddenPagesInARow
    let gaveUp = onlyHiddenPosts && !skipPage

    if !loadingMore {
      listRequest = request
      var newLoadedEntitiesIds: Set<String> = []
      let uniqueEntities = shownEntities.filter { newLoadedEntitiesIds.insert($0.fullname).inserted }
      displayMode = skipPage ? .items : gaveUp ? .onlyHiddenPosts : uniqueEntities.isEmpty ? .empty : reachedEnd ? .endOfFeed : .items
      entities = uniqueEntities
      self.lastElementId = after
      loadedEntitiesIds = newLoadedEntitiesIds
    } else {
      var newLoadedEntitiesIds = loadedEntitiesIds
      var newEntities = entities
      for entity in shownEntities where newLoadedEntitiesIds.insert(entity.fullname).inserted {
        newEntities.append(entity)
      }
      displayMode = reachedEnd ? (newEntities.isEmpty ? .empty : .endOfFeed) : gaveUp ? .onlyHiddenPosts : .items
      entities = newEntities
      self.lastElementId = after
      loadedEntitiesIds = newLoadedEntitiesIds
    }

    if skipPage {
      isLoadingMore = true
      await fetchPage(loadingMore: true, after: after, hiddenPagesInARow: hiddenPagesInARow + 1, request: request, requestID: requestID)
    }
  }

  private func holdRateLimitedFetch(paging: Bool, clearList: Bool, resetAt: Date, authorization: RedditCredential.AuthorizationID?) {
    if paging {
      failedLoadingMore = true
      withAnimation { displayMode = .error }
    } else {
      currentTask = nil
      currentRequestID = nil
      currentTaskIsReload = false
      isLoadingMore = false
      initialLoadStarted = true
      self.authorization = authorization
      if clearList {
        entities = []
        loadedEntitiesIds = []
        lastElementId = nil
      }
      failedLoadingMore = false
      withAnimation { displayMode = .error }
    }
    scheduleRateLimitRetry(until: resetAt, authorization: authorization)
  }

  private func scheduleRateLimitRetry(until resetAt: Date, authorization: RedditCredential.AuthorizationID?) {
    rateLimitRetryTask?.cancel()
    let sleepUntil = sleepUntil
    rateLimitRetryTask = Task { @MainActor [weak self] in
      await sleepUntil(resetAt)
      guard let self, !Task.isCancelled else { return }
      self.rateLimitRetryTask = nil
      guard self.displayMode == .error, self.currentTask == nil, self.currentCredential()?.authorizationID == authorization else { return }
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
      if hidesRead, data.helioSeen ?? false {
        return false
      }
      return !visibility.hides(data)
    }
  }

  func dropFilteredPosts() async {
    let remaining = withoutHiddenPosts(entities, includingRead: false)
    guard remaining.count != entities.count else { return }
    withAnimation { entities = remaining }
    guard remaining.isEmpty, currentTask == nil else { return }
    if canLoadMore {
      await loadMore()
    } else if displayMode == .endOfFeed || displayMode == .items {
      withAnimation { displayMode = .empty }
    }
  }

  func elementAppeared(entity: RedditEntityType, prefetchMedia: Bool = true) {
    guard let index = indexByID[entity.id] else { return }
    if !entities.isEmpty, index >= entities.count - 7 {
      if currentTask != nil, currentTaskIsReload {
        loadMoreHeldBack = true
      } else if displayMode == .items, currentTask == nil {
        startFetch(loadingMore: true)
      }
    }
    guard prefetchMedia else { return }

    let start = index - prefetchRange < 0 ? 0 : index - prefetchRange
    let end = index + (prefetchRange + 1) > entities.count ? entities.count : index + (prefetchRange + 1)
    let toPrefetch = start < end ? Array(entities[start ..< end]) : []
    let reqs = getImgReqsFrom(toPrefetch)

    Post.prefetcher.startPrefetching(with: reqs)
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

  func elementDisappeared(entity: RedditEntityType) {
    let reqs = getImgReqsFrom([entity])
    Post.prefetcher.stopPrefetching(with: reqs)
  }

  private func getImgReqsFrom(_ entities: [RedditEntityType]) -> [ImageRequest] {
    entities.reduce([] as [ImageRequest]) { partialResult, entity in
      var newPartial = partialResult
      switch entity {
      case let .post(post):
        if let avatarImgReq = post.helioData?.avatarImageRequest {
          newPartial.append(avatarImgReq)
        }
        if let extractedMedia = post.helioData?.extractedMedia {
          switch extractedMedia {
          case let .comment(comment):
            break
          case let .imgs(imgsExtracted):
            newPartial = newPartial + imgsExtracted.map(\.request)
          case let .link(link):
            if let imgReq = link.imageReq {
              newPartial.append(imgReq)
            }
          case let .video(video):
            break
          case let .yt(video):
            newPartial.append(video.thumbnailRequest)
          case .streamable:
            break
          case .repost:
            break
          case .post:
            break
          case .subreddit:
            break
          case .user:
            break
          }
        }
      default: break
      }
      return newPartial
    }
  }
}
