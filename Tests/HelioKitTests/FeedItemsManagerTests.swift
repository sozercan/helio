import Defaults
import Foundation
import Testing
@testable import HelioKit

@MainActor
@Suite(.serialized)
struct FeedItemsManagerTests {
  static let testCredential = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant")
  func post(_ id: String, read: Bool) -> RedditEntityType {
    let post = Post(id: id)
    post.data = PostData.fixture(id: id, helioSeen: read)
    return .post(post)
  }

  func ids(_ entities: [RedditEntityType]) -> [String] {
    entities.compactMap {
      guard case let .post(post) = $0 else { return nil }
      return post.data?.id
    }
  }

  private func makeManager(hideReadPosts: Bool, pages: [String: PageResult<RedditEntityType>]) -> (FeedItemsManager, () -> [String?]) {
    var requested: [String?] = []
    let manager = FeedItemsManager(sorting: nil, hideReadPosts: hideReadPosts, currentCredential: { Self.testCredential }, fetchFn: { after, _, _, _, _ in
      requested.append(after)
      return pages[after ?? "first"] ?? .page([], nil)
    })
    manager.chunkSize = 2
    return (manager, { requested })
  }

  func withHideOnRead(_ enabled: Bool, _ body: () async -> Void) async {
    let previous = Defaults[.PostLinkDefSettings].hideOnRead
    Defaults[.PostLinkDefSettings].hideOnRead = enabled
    await body()
    Defaults[.PostLinkDefSettings].hideOnRead = previous
  }

  @Test func skipsPagesWhosePostsWereAllRead() async {
    await withHideOnRead(true) {
      let (manager, requested) = makeManager(hideReadPosts: true, pages: [
        "first": .page([post("a", read: true), post("b", read: true)], "p2"),
        "p2": .page([post("c", read: true), post("d", read: false)], "p3"),
      ])
      await manager.reload()

      #expect(requested() == [nil, "p2"])
      #expect(ids(manager.entities) == ["d"])
      #expect(manager.lastElementId == "p3")
      #expect(manager.displayMode == .items)
    }
  }

  @Test func keepsReadPostsWhenSettingIsOff() async {
    await withHideOnRead(false) {
      let (manager, requested) = makeManager(hideReadPosts: true, pages: [
        "first": .page([post("a", read: true), post("b", read: false)], "p2"),
      ])
      await manager.reload()

      #expect(requested() == [nil])
      #expect(ids(manager.entities) == ["a", "b"])
    }
  }

  @Test func keepsReadPostsInFeedsThatDontHideThem() async {
    await withHideOnRead(true) {
      let (manager, _) = makeManager(hideReadPosts: false, pages: [
        "first": .page([post("a", read: true), post("b", read: true)], "p2"),
      ])
      await manager.reload()

      #expect(ids(manager.entities) == ["a", "b"])
    }
  }

  @Test func includesHiddenPostsPropagatesVisibilityAndTogglesFiltering() async {
    var showHidden = true
    var seenVisibilities: [PostVisibility] = []
    let hiddenPost = Post(id: "hidden1")
    hiddenPost.data = PostData.fixture(id: "hidden1", title: "Hidden", author: "alice", helioSeen: false)
    let blockedPost = Post(id: "blocked1")
    blockedPost.data = PostData.fixture(id: "blocked1", title: "Blocked", author: "blocked_author", helioSeen: false)
    let filteredPost = Post(id: "filtered1")
    filteredPost.data = PostData.fixture(id: "filtered1", title: "Filtered", author: "filtered_user", helioSeen: false)
    let visiblePost = Post(id: "visible1")
    visiblePost.data = PostData.fixture(id: "visible1", title: "Visible", author: "bob", helioSeen: false)

    let hiddenSnapshot = HiddenContent.Snapshot(
      postIDs: ["t3_hidden1"],
      authors: ["blocked_author"],
      unhiddenIDs: [],
    )
    let contentFilter = ContentFilter(ContentFilterDefSettings(users: ["filtered_user"]))

    let manager = FeedItemsManager(
      sorting: nil,
      hideReadPosts: false,
      hideFilteredContent: true,
      contentFilter: { contentFilter },
      hiddenContent: { hiddenSnapshot },
      moderationApplies: { true },
      includesHiddenPosts: { showHidden },
      currentCredential: { Self.testCredential },
      fetchFn: { _, _, _, _, context in
        seenVisibilities.append(context.visibility)
        return .page([.post(hiddenPost), .post(blockedPost), .post(filteredPost), .post(visiblePost)], nil)
      },
    )

    await manager.reload()
    #expect(seenVisibilities.last?.hiddenPostIDs.isEmpty == true)
    #expect(seenVisibilities.last?.blockedAuthors == ["blocked_author"])
    #expect(ids(manager.entities) == ["hidden1", "visible1"])

    showHidden = false
    await manager.reload()
    #expect(seenVisibilities.last?.hiddenPostIDs == ["t3_hidden1"])
    #expect(ids(manager.entities) == ["visible1"])
  }

  @Test func offersToContinueAfterTooManyPagesOfReadPosts() async {
    await withHideOnRead(true) {
      var pages: [String: PageResult<RedditEntityType>] = [:]
      for i in 0 ..< 10 {
        pages[i == 0 ? "first" : "p\(i)"] = .page([post("a\(i)", read: true), post("b\(i)", read: true)], "p\(i + 1)")
      }
      let (manager, requested) = makeManager(hideReadPosts: true, pages: pages)
      await manager.reload()

      #expect(requested().count == 6)
      #expect(manager.entities.isEmpty)
      #expect(manager.displayMode == .onlyHiddenPosts)
      #expect(manager.canLoadMore)

      await manager.loadMore()
      #expect(requested()[6] == "p6")
    }
  }

  @Test func treatsAMissingCursorAsTheEndOfTheFeed() async {
    await withHideOnRead(false) {
      let (manager, _) = makeManager(hideReadPosts: false, pages: [
        "first": .page([post("a", read: false), post("b", read: false)], nil),
      ])
      await manager.reload()

      #expect(manager.displayMode == .endOfFeed)
    }
  }

  @Test func showsEmptyFeedWhenEveryPostWasReadAndThereIsNoMore() async {
    await withHideOnRead(true) {
      let (manager, requested) = makeManager(hideReadPosts: true, pages: [
        "first": .page([post("a", read: true)], nil),
      ])
      await manager.reload()

      #expect(requested() == [nil])
      #expect(manager.entities.isEmpty)
      #expect(manager.displayMode == .empty)
    }
  }

  @MainActor
  private final class ControlledFetch {
    typealias Answer = PageResult<RedditEntityType>
    struct Request {
      let after: String?
      let sorting: SubListingSortOption?
      let query: FeedQuery?
      let limit: Int
      let credential: RedditCredential
      let continuation: CheckedContinuation<Answer, Never>
    }

    var requests: [Request] = []
    private var waiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    func fetch(_ after: String?, _ sorting: SubListingSortOption?, _ query: FeedQuery?, _ searchSort: SearchSort, _ context: FeedItemsManager.FetchContext) async -> Answer {
      await withCheckedContinuation { continuation in
        requests.append(Request(after: after, sorting: sorting, query: query, limit: context.limit, credential: context.credential, continuation: continuation))
        let ready = waiters.filter { requests.count >= $0.count }
        waiters.removeAll { requests.count >= $0.count }
        ready.forEach { $0.continuation.resume() }
      }
    }

    func waitForRequests(_ count: Int) async {
      if requests.count >= count {
        return
      }
      await withCheckedContinuation { waiters.append((count, $0)) }
    }

    func complete(_ index: Int, with page: Answer) {
      requests[index].continuation.resume(returning: page)
    }
  }

  @Test(arguments: [false, true]) func newerRefreshOwnsTheFeedEvenWhenOlderFetchCompletes(fails: Bool) async {
    let fetch = ControlledFetch()
    let manager = FeedItemsManager(sorting: nil, currentCredential: { Self.testCredential }, fetchFn: fetch.fetch)
    manager.chunkSize = 2
    let old = Task { await manager.reload() }
    await fetch.waitForRequests(1)
    let new = Task { await manager.reload() }
    await fetch.waitForRequests(2)
    fetch.complete(1, with: .page([post("new", read: false)], nil))
    await new.value
    fetch.complete(0, with: fails ? .failed : .page([post("old", read: false)], "old-cursor"))
    await old.value

    #expect(ids(manager.entities) == ["new"])
    #expect(manager.lastElementId == nil)
    #expect(manager.displayMode == .endOfFeed)
  }

  @Test func supersededPageDoesNotAppendOrReleaseTheNewRefresh() async {
    let fetch = ControlledFetch()
    let manager = FeedItemsManager(sorting: nil, currentCredential: { Self.testCredential }, fetchFn: fetch.fetch)
    manager.chunkSize = 2
    let first = Task { await manager.reload() }
    await fetch.waitForRequests(1)
    fetch.complete(0, with: .page([post("a", read: false), post("b", read: false)], "p2"))
    await first.value
    let page = Task { await manager.loadMore() }
    await fetch.waitForRequests(2)
    let refresh = Task { await manager.reload() }
    await fetch.waitForRequests(3)
    fetch.complete(1, with: .page([post("stale", read: false)], nil))
    await page.value

    manager.elementAppeared(entity: manager.entities[1])
    #expect(fetch.requests.count == 3)
    #expect(ids(manager.entities) == ["a", "b"])
    fetch.complete(2, with: .page([post("fresh", read: false)], nil))
    await refresh.value
    #expect(ids(manager.entities) == ["fresh"])
  }

  @Test func appearingRowsReserveOnlyOnePageRequest() async {
    let fetch = ControlledFetch()
    let manager = FeedItemsManager(sorting: nil, currentCredential: { Self.testCredential }, fetchFn: fetch.fetch)
    manager.chunkSize = 2
    let first = Task { await manager.reload() }
    await fetch.waitForRequests(1)
    fetch.complete(0, with: .page([post("a", read: false), post("b", read: false)], "p2"))
    await first.value
    manager.elementAppeared(entity: manager.entities[0])
    manager.elementAppeared(entity: manager.entities[1])
    await fetch.waitForRequests(2)
    #expect(fetch.requests.count == 2)
    #expect(fetch.requests[1].after == "p2")
    fetch.complete(1, with: .page([post("c", read: false)], nil))
    await manager.loadMore()
    #expect(ids(manager.entities) == ["a", "b", "c"])
  }

  @Test func cancelledCallerDoesNotStartARequest() async {
    let fetch = ControlledFetch()
    let manager = FeedItemsManager(sorting: nil, currentCredential: { Self.testCredential }, fetchFn: fetch.fetch)
    let task = Task { await manager.reload() }
    task.cancel()
    await task.value
    #expect(fetch.requests.isEmpty)
  }

  @Test func hiddenPagesUseOneQuerySnapshot() async {
    await withHideOnRead(true) {
      let fetch = ControlledFetch()
      let manager = FeedItemsManager(sorting: nil, hideReadPosts: true, currentCredential: { Self.testCredential }, fetchFn: fetch.fetch)
      manager.chunkSize = 2
      manager.searchQuery.setNow("original")
      let task = Task { await manager.reload() }
      await fetch.waitForRequests(1)
      manager.searchQuery.setNow("changed")
      fetch.complete(0, with: .page([post("a", read: true), post("b", read: true)], "p2"))
      await fetch.waitForRequests(2)
      #expect(fetch.requests.map(\.query?.text) == ["original", "original"])
      #expect(manager.isLoadingMore)
      fetch.complete(1, with: .page([post("visible", read: false)], nil))
      await task.value
      #expect(ids(manager.entities) == ["visible"])
    }
  }

  @Test func hiddenPagesKeepTheirLimitUntilTheNextRequestChain() async {
    await withHideOnRead(true) {
      let fetch = ControlledFetch()
      let manager = FeedItemsManager(sorting: nil, hideReadPosts: true, currentCredential: { Self.testCredential }, fetchFn: fetch.fetch)
      manager.chunkSize = 2
      let task = Task { await manager.reload() }
      await fetch.waitForRequests(1)
      manager.chunkSize = 1
      fetch.complete(0, with: .page([post("a", read: true), post("b", read: true)], "p2"))
      await fetch.waitForRequests(2)
      #expect(fetch.requests.map(\.limit) == [2, 2])
      fetch.complete(1, with: .page([post("c", read: true), post("d", read: true)], "p3"))
      await fetch.waitForRequests(3)
      #expect(fetch.requests.map(\.limit) == [2, 2, 2])
      fetch.complete(2, with: .page([post("visible", read: false), post("also-visible", read: false)], "p4"))
      await task.value
      #expect(manager.displayMode == .items)

      let next = Task { await manager.loadMore() }
      await fetch.waitForRequests(4)
      #expect(fetch.requests[3].limit == 1)
      #expect(fetch.requests[3].after == "p4")
      fetch.complete(3, with: .page([post("last", read: false)], nil))
      await next.value
      #expect(manager.displayMode == .endOfFeed)
    }
  }

  @Test(arguments: [false, true]) func aReplacedGrantCannotPublishBeforeTheViewReloads(fails: Bool) async {
    let fetch = ControlledFetch()
    var account = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-original-grant")
    let manager = FeedItemsManager(sorting: nil, currentCredential: { account }, fetchFn: fetch.fetch)
    let old = Task { await manager.reload() }
    await fetch.waitForRequests(1)
    account.replaceGrant("placeholder-replacement-grant")
    fetch.complete(0, with: fails ? .failed : .page([post("old", read: false)], "old-cursor"))
    await old.value
    #expect(manager.entities.isEmpty)
    #expect(manager.lastElementId == nil)
    #expect(manager.displayMode == .loading)
  }

  @Test func paginationAfterSameIDReauthorizationStartsWithoutTheOldCursor() async {
    let fetch = ControlledFetch()
    var account = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-original-grant")
    let manager = FeedItemsManager(sorting: nil, currentCredential: { account }, fetchFn: fetch.fetch)
    manager.chunkSize = 2
    let first = Task { await manager.reload() }
    await fetch.waitForRequests(1)
    fetch.complete(0, with: .page([post("same", read: false), post("old", read: false)], "old-cursor"))
    await first.value
    account.replaceGrant("placeholder-replacement-grant")
    let next = Task { await manager.loadMore() }
    await fetch.waitForRequests(2)
    #expect(fetch.requests[1].after == nil)
    #expect(manager.entities.isEmpty)
    #expect(manager.lastElementId == nil)
    fetch.complete(1, with: .page([post("same", read: false), post("new", read: false)], nil))
    await next.value
    #expect(ids(manager.entities) == ["same", "new"])
  }

  @Test func appearingRowDoesNotPrefetchAfterAnAccountChangeClearsTheFeed() async {
    var account: RedditCredential? = Self.testCredential
    let rows = (0 ..< 5).map { post("old-\($0)", read: false) }
    let manager = FeedItemsManager(sorting: nil, currentCredential: { account }, fetchFn: { _, _, _, _, _ in .page(rows, "old-cursor") })
    await manager.reload()
    account = nil
    manager.elementAppeared(entity: rows[4])
    #expect(manager.entities.isEmpty)
    #expect(manager.displayMode == .error(.reload, .notSignedIn))
  }

  @Test func repeatedAppearanceLoadsOnlyOnce() async {
    let fetch = ControlledFetch()
    let manager = FeedItemsManager(sorting: nil, currentCredential: { Self.testCredential }, fetchFn: fetch.fetch)
    let first = Task { await manager.loadIfNeeded() }
    await fetch.waitForRequests(1)
    await manager.loadIfNeeded()
    #expect(fetch.requests.count == 1)
    fetch.complete(0, with: .page([], nil))
    await first.value
    await manager.loadIfNeeded()
    #expect(manager.displayMode == .empty)
    #expect(fetch.requests.count == 1)
  }

  @Test func retryRestartsTheFailedFirstPage() async {
    var cursors: [String?] = []
    let manager = FeedItemsManager(sorting: nil, currentCredential: { Self.testCredential }, fetchFn: { after, _, _, _, _ in
      cursors.append(after)
      return cursors.count == 1 ? .failed : .page([self.post("a", read: false)], nil)
    })
    await manager.reload()
    #expect(manager.displayMode == .error(.reload, .network(nil)))
    await manager.retry()
    #expect(cursors == [nil, nil])
    #expect(manager.displayMode == .endOfFeed)
    #expect(ids(manager.entities) == ["a"])
  }

  @Test func retryResumesTheFailedPageWithoutLosingExistingItems() async {
    var cursors: [String?] = []
    let manager = FeedItemsManager(sorting: nil, currentCredential: { Self.testCredential }, fetchFn: { after, _, _, _, _ in
      cursors.append(after)
      if after == nil {
        return .page([self.post("a", read: false), self.post("b", read: false)], "p2")
      }
      return cursors.count == 2 ? .failed : .page([self.post("c", read: false)], nil)
    })
    manager.chunkSize = 2
    await manager.reload()
    await manager.loadMore()
    #expect(manager.displayMode == .error(.page, .network(nil)))
    manager.elementAppeared(entity: manager.entities[1])
    #expect(cursors == [nil, "p2"])
    await manager.retry()
    #expect(cursors == [nil, "p2", "p2"])
    #expect(ids(manager.entities) == ["a", "b", "c"])
    #expect(manager.displayMode == .endOfFeed)
  }

  @Test func clearingAFeedClearsItsCursorAndDeduplicationIndex() async {
    let fetch = ControlledFetch()
    let manager = FeedItemsManager(sorting: nil, currentCredential: { Self.testCredential }, fetchFn: fetch.fetch)
    manager.chunkSize = 2
    let first = Task { await manager.reload() }
    await fetch.waitForRequests(1)
    fetch.complete(0, with: .page([post("a", read: false), post("b", read: false)], "p2"))
    await first.value
    let reload = Task { await manager.reload(clearItems: true) }
    await fetch.waitForRequests(2)
    #expect(manager.entities.isEmpty)
    #expect(manager.lastElementId == nil)
    #expect(manager.displayMode == .loading)
    #expect(!manager.isLoadingMore)
    fetch.complete(1, with: .page([post("a", read: false)], nil))
    await reload.value
    #expect(ids(manager.entities) == ["a"])
  }
}

extension FeedItemsManagerTests {
  @Test func keepsPagingAfterAShortPageThatHasACursor() async {
    let (manager, requested) = makeManager(hideReadPosts: false, pages: [
      "first": .page([post("a", read: false)], "p2"),
      "p2": .page([post("b", read: false), post("c", read: false)], nil),
    ])
    await manager.reload()
    #expect(manager.displayMode == .items)

    await manager.loadMore()
    #expect(requested() == [nil, "p2"])
    #expect(ids(manager.entities) == ["a", "b", "c"])
    #expect(manager.displayMode == .endOfFeed)
  }

  @Test func anEmptyPageEndsPaginationEvenIfItHasACursor() async {
    let (manager, requested) = makeManager(hideReadPosts: false, pages: [
      "first": .page([post("a", read: false), post("b", read: false)], "p2"),
      "p2": .page([], "p3"),
    ])
    await manager.reload()
    await manager.loadMore()
    #expect(manager.displayMode == .endOfFeed)
    await manager.loadMore()
    #expect(requested() == [nil, "p2"])
    #expect(ids(manager.entities) == ["a", "b"])
  }

  @Test func retryingAFailedQueryChangeStartsFromTheFirstPage() async {
    var newSortFails = true
    var requests: [String] = []
    let manager = FeedItemsManager(sorting: .hot, currentCredential: { Self.testCredential }, fetchFn: { after, sorting, _, _, _ in
      let sort = sorting == .hot ? "hot" : "new"
      requests.append("\(sort)/\(after ?? "first")")
      if sorting == .hot {
        return .page([post("hot1", read: false)], "h2")
      }
      return newSortFails ? .failed : .page([post("new1", read: false)], "n2")
    })
    manager.chunkSize = 1
    await manager.reload()

    manager.sorting = .new
    await manager.reload()
    #expect(manager.displayMode == .error(.reload, .network(nil)))
    #expect(ids(manager.entities) == ["hot1"])
    #expect(manager.lastElementId == "h2")

    newSortFails = false
    await manager.retry()
    #expect(requests == ["hot/first", "new/first", "new/first"])
    #expect(ids(manager.entities) == ["new1"])
    #expect(manager.lastElementId == "n2")
    #expect(manager.displayMode == .items)
  }

  @Test(arguments: [false, true]) func aSupersededQueryChangeCannotReplaceTheNewList(fails: Bool) async {
    let fetch = ControlledFetch()
    let manager = FeedItemsManager(sorting: .hot, currentCredential: { Self.testCredential }, fetchFn: fetch.fetch)
    manager.chunkSize = 1
    let old = Task { await manager.reload() }
    await fetch.waitForRequests(1)
    manager.sorting = .new
    let new = Task { await manager.reload() }
    await fetch.waitForRequests(2)
    fetch.complete(1, with: .page([post("new", read: false)], "n2"))
    await new.value
    fetch.complete(0, with: fails ? .failed : .page([post("old", read: false)], "h2"))
    await old.value

    #expect(fetch.requests.map(\.sorting) == [.hot, .new])
    #expect(ids(manager.entities) == ["new"])
    #expect(manager.lastElementId == "n2")
    #expect(manager.displayMode == .items)
  }

  @Test func aSupersededFirstPageDoesntFreeTheLoadMoreSlot() async {
    let fetch = ControlledFetch()
    let manager = FeedItemsManager(sorting: .hot, currentCredential: { Self.testCredential }, fetchFn: fetch.fetch)
    manager.chunkSize = 2
    let old = Task { await manager.reload() }
    await fetch.waitForRequests(1)
    manager.sorting = .new
    let new = Task { await manager.reload() }
    await fetch.waitForRequests(2)
    fetch.complete(1, with: .page([post("a", read: false), post("b", read: false)], "p2"))
    await new.value

    manager.elementAppeared(entity: manager.entities[0])
    await fetch.waitForRequests(3)
    fetch.complete(0, with: .page([post("old", read: false)], "h2"))
    await old.value

    manager.elementAppeared(entity: manager.entities[1])
    #expect(fetch.requests.count == 3)
    #expect(fetch.requests[2].after == "p2")
    #expect(fetch.requests[2].sorting == .new)
    fetch.complete(2, with: .page([post("c", read: false)], "p3"))
    await manager.loadMore()
    #expect(fetch.requests.count == 3)
    #expect(ids(manager.entities) == ["a", "b", "c"])
  }

  @Test func holdsLoadMoreUntilTheNewFirstPageLands() async {
    let fetch = ControlledFetch()
    let manager = FeedItemsManager(sorting: nil, currentCredential: { Self.testCredential }, fetchFn: fetch.fetch)
    manager.chunkSize = 1
    let first = Task { await manager.reload() }
    await fetch.waitForRequests(1)
    fetch.complete(0, with: .page([post("a", read: false)], "p2"))
    await first.value

    let refresh = Task { await manager.reload() }
    await fetch.waitForRequests(2)
    manager.elementAppeared(entity: manager.entities[0])
    manager.elementAppeared(entity: manager.entities[0])
    #expect(fetch.requests.map(\.after) == [nil, nil])
    #expect(ids(manager.entities) == ["a"])

    fetch.complete(1, with: .page([post("a", read: false)], "q2"))
    await fetch.waitForRequests(3)
    #expect(fetch.requests.map(\.after) == [nil, nil, "q2"])
    fetch.complete(2, with: .page([post("c", read: false)], nil))
    await refresh.value
    await manager.loadMore()
    #expect(fetch.requests.count == 3)
    #expect(ids(manager.entities) == ["a", "c"])
    #expect(manager.displayMode == .endOfFeed)
  }

  @Test(arguments: [false, true]) func aRefreshCarriesOverTheLoadMoreItReplaces(fails: Bool) async {
    let fetch = ControlledFetch()
    let manager = FeedItemsManager(sorting: .hot, currentCredential: { Self.testCredential }, fetchFn: fetch.fetch)
    manager.chunkSize = 1
    let first = Task { await manager.reload() }
    await fetch.waitForRequests(1)
    fetch.complete(0, with: .page([post("a", read: false)], "p2"))
    await first.value
    let oldPage = Task { await manager.loadMore() }
    await fetch.waitForRequests(2)

    manager.sorting = .new
    let refresh = Task { await manager.reload() }
    await fetch.waitForRequests(3)
    manager.sorting = .hot
    fetch.complete(2, with: .page([post("a", read: false)], "q2"))
    await fetch.waitForRequests(4)
    #expect(fetch.requests.map(\.after) == [nil, "p2", nil, "q2"])
    #expect(fetch.requests.map(\.sorting) == [.hot, .hot, .new, .new])
    fetch.complete(3, with: .page([post("c", read: false)], nil))
    await refresh.value
    await manager.loadMore()

    fetch.complete(1, with: fails ? .failed : .page([post("stale", read: false)], "p3"))
    await oldPage.value
    #expect(fetch.requests.count == 4)
    #expect(ids(manager.entities) == ["a", "c"])
    #expect(manager.lastElementId == nil)
    #expect(manager.displayMode == .endOfFeed)
  }

  @Test func aLoadMoreCancelledBeforeItStartsFetchesNothing() async {
    let (manager, requested) = makeManager(hideReadPosts: false, pages: [
      "first": .page([post("a", read: false), post("b", read: false)], "p2"),
    ])
    await manager.reload()
    let loadMore = Task { await manager.loadMore() }
    loadMore.cancel()
    await loadMore.value
    #expect(requested() == [nil])
    #expect(manager.displayMode == .items)
  }

  @Test func loadingMoreUsesTheQueryTheListWasFetchedWith() async {
    let fetch = ControlledFetch()
    let manager = FeedItemsManager(sorting: .hot, currentCredential: { Self.testCredential }, fetchFn: fetch.fetch)
    manager.chunkSize = 1
    manager.searchQuery.setNow("original")
    let first = Task { await manager.reload() }
    await fetch.waitForRequests(1)
    fetch.complete(0, with: .page([post("a", read: false)], "h2"))
    await first.value

    manager.sorting = .new
    manager.searchQuery.setNow("changed")
    manager.chunkSize = 2
    let next = Task { await manager.loadMore() }
    await fetch.waitForRequests(2)
    #expect(fetch.requests.map(\.after) == [nil, "h2"])
    #expect(fetch.requests.map(\.sorting) == [.hot, .hot])
    #expect(fetch.requests.map(\.query?.text) == ["original", "original"])
    #expect(fetch.requests.map(\.limit) == [1, 2])
    fetch.complete(1, with: .page([post("b", read: false)], "h3"))
    await next.value
    #expect(ids(manager.entities) == ["a", "b"])
    #expect(manager.displayMode == .items)
  }

  @Test func changingTheQueryLeavesTheSpinnerToTheReload() async {
    let (manager, _) = makeManager(hideReadPosts: false, pages: [
      "first": .page([post("a", read: false), post("b", read: false)], "p2"),
    ])
    manager.sorting = .hot
    await manager.reload()
    #expect(manager.displayMode == .items)

    manager.sorting = .hot
    manager.sorting = .new
    manager.sorting = .hot
    #expect(manager.displayMode == .items)
  }
}

extension FeedItemsManagerTests {
  @Test func signedOutRequestsFailWithoutCallingTheAdapter() async {
    var dispatched = false
    let manager = FeedItemsManager(sorting: nil, currentCredential: { nil }, fetchFn: { _, _, _, _, _ in
      dispatched = true
      return .page([], nil)
    })
    await manager.reload()
    #expect(!dispatched)
    #expect(manager.displayMode == .error(.reload, .notSignedIn))
    #expect(manager.entities.isEmpty && manager.lastElementId == nil)
  }

  @Test func pageChainsCaptureTheCurrentTokenWithoutChangingAuthorization() async {
    let fetch = ControlledFetch()
    var account = Self.testCredential
    let manager = FeedItemsManager(sorting: nil, currentCredential: { account }, fetchFn: fetch.fetch)
    let first = Task { await manager.reload() }
    await fetch.waitForRequests(1)
    fetch.complete(0, with: .page([post("first", read: false)], "p2"))
    await first.value
    account.replaceToken(.init(token: "placeholder-renewed-token", expiration: 3600, lastRefresh: Date()))
    let next = Task { await manager.loadMore() }
    await fetch.waitForRequests(2)
    #expect(fetch.requests[1].after == "p2")
    #expect(fetch.requests[1].credential.accessToken?.token == "placeholder-renewed-token")
    #expect(fetch.requests[1].credential.authorizationID == fetch.requests[0].credential.authorizationID)
    fetch.complete(1, with: .page([post("second", read: false)], nil))
    await next.value
    #expect(ids(manager.entities) == ["first", "second"])
  }
}

extension FeedItemsManagerTests {
  @Test(arguments: [false, true]) func nonClearingRefreshKeepsRowsVisibleUntilItFinishes(fails: Bool) async {
    let fetch = ControlledFetch()
    let manager = FeedItemsManager(sorting: nil, currentCredential: { Self.testCredential }, fetchFn: fetch.fetch)
    let first = Task { await manager.reload() }
    await fetch.waitForRequests(1)
    fetch.complete(0, with: .page([post("visible", read: false)], nil))
    await first.value
    let refresh = Task { await manager.reload(clearItems: false) }
    await fetch.waitForRequests(2)
    #expect(ids(manager.entities) == ["visible"])
    #expect(manager.displayMode == .items)
    fetch.complete(1, with: fails ? .failed : .page([post("replacement", read: false)], nil))
    await refresh.value
    #expect(ids(manager.entities) == (fails ? ["visible"] : ["replacement"]))
    #expect(manager.displayMode == (fails ? .error(.reload, .network(nil)) : .endOfFeed))
  }

  @Test func deduplicatesRepeatedPostsWithinTheFirstPage() async {
    await withHideOnRead(false) {
      let (manager, _) = makeManager(hideReadPosts: false, pages: [
        "first": .page([post("a", read: false), post("b", read: false), post("a", read: false), post("c", read: false), post("b", read: false)], "p2"),
      ])
      await manager.reload()

      #expect(ids(manager.entities) == ["a", "b", "c"])
      #expect(manager.displayMode == .items)
    }
  }

  @Test func holdsNextPageWhileRateLimitedAndAutoReloadsAtReset() async {
    await withHideOnRead(false) {
      var limitedUntil: Date?
      var requested: [String?] = []
      var sleepContinuation: CheckedContinuation<Void, Never>?
      let manager = FeedItemsManager(
        sorting: nil,
        hideReadPosts: false,
        currentCredential: { Self.testCredential },
        rateLimitedUntil: { _, _ in limitedUntil },
        sleepUntil: { _ in
          await withCheckedContinuation { continuation in
            sleepContinuation = continuation
          }
        },
        fetchFn: { after, _, _, _, _ in
          requested.append(after)
          if after == nil {
            return .page([post("p1", read: false)], "c2")
          }
          return .page([post("p2", read: false)], nil)
        },
      )

      await manager.reload()
      #expect(ids(manager.entities) == ["p1"])
      #expect(requested == [nil])

      limitedUntil = Date().addingTimeInterval(60)
      await manager.loadMore()
      #expect(requested == [nil])
      #expect(manager.displayMode == .error(.page, .rateLimited(until: limitedUntil)))

      limitedUntil = nil
      for _ in 0 ..< 50 where sleepContinuation == nil {
        try? await Task.sleep(for: .milliseconds(10))
      }
      sleepContinuation?.resume()
      for _ in 0 ..< 50 where manager.displayMode.isError || requested.count < 2 {
        try? await Task.sleep(for: .milliseconds(10))
      }

      #expect(requested == [nil, "c2"])
      #expect(ids(manager.entities) == ["p1", "p2"])
      #expect(manager.displayMode == .endOfFeed)
    }
  }

  @Test func autoReloadsFailedFirstPageWhenRateLimitResets() async {
    await withHideOnRead(false) {
      var limitedUntil: Date?
      var attempts = 0
      var sleepContinuation: CheckedContinuation<Void, Never>?
      let manager = FeedItemsManager(
        sorting: nil,
        hideReadPosts: false,
        currentCredential: { Self.testCredential },
        rateLimitedUntil: { _, _ in limitedUntil },
        sleepUntil: { _ in
          await withCheckedContinuation { continuation in
            sleepContinuation = continuation
          }
        },
        fetchFn: { _, _, _, _, _ in
          attempts += 1
          if attempts == 1 {
            let resetAt = Date().addingTimeInterval(60)
            limitedUntil = resetAt
            return .failure(.rateLimited(until: resetAt))
          }
          return .page([post("recovered", read: false)], nil)
        },
      )

      await manager.reload()
      #expect(attempts == 1)
      #expect(manager.displayMode == .error(.reload, .rateLimited(until: limitedUntil)))

      limitedUntil = nil
      for _ in 0 ..< 50 where sleepContinuation == nil {
        try? await Task.sleep(for: .milliseconds(10))
      }
      sleepContinuation?.resume()
      for _ in 0 ..< 50 where manager.displayMode.isError || attempts < 2 {
        try? await Task.sleep(for: .milliseconds(10))
      }

      #expect(attempts == 2)
      #expect(ids(manager.entities) == ["recovered"])
      #expect(manager.displayMode == .endOfFeed)
    }
  }

  @Test func rateLimitedReloadCancelsInFlightFetchAndStillAutoRetriesAtReset() async {
    await withHideOnRead(false) {
      let fetch = ControlledFetch()
      var limitedUntil: Date?
      var sleepContinuation: CheckedContinuation<Void, Never>?
      let manager = FeedItemsManager(
        sorting: nil,
        hideReadPosts: false,
        currentCredential: { Self.testCredential },
        rateLimitedUntil: { _, _ in limitedUntil },
        sleepUntil: { _ in
          await withCheckedContinuation { continuation in
            sleepContinuation = continuation
          }
        },
        fetchFn: fetch.fetch,
      )

      let inFlight = Task { await manager.reload() }
      await fetch.waitForRequests(1)

      limitedUntil = Date().addingTimeInterval(60)
      await manager.reload()
      #expect(manager.displayMode == .error(.reload, .rateLimited(until: limitedUntil)))

      limitedUntil = nil
      for _ in 0 ..< 50 where sleepContinuation == nil {
        try? await Task.sleep(for: .milliseconds(10))
      }
      sleepContinuation?.resume()
      await fetch.waitForRequests(2)
      fetch.complete(0, with: .failed)
      await inFlight.value
      fetch.complete(1, with: .page([post("fresh", read: false)], nil))
      for _ in 0 ..< 50 where manager.displayMode != .endOfFeed {
        try? await Task.sleep(for: .milliseconds(10))
      }

      #expect(ids(manager.entities) == ["fresh"])
      #expect(manager.displayMode == .endOfFeed)
    }
  }

  @Test func rateLimitedLoadMoreDoesNotOverwritePendingFirstPageReload() async {
    await withHideOnRead(false) {
      var limitedUntil: Date?
      var sleepContinuations: [CheckedContinuation<Void, Never>] = []
      var requests: [(after: String?, sorting: SubListingSortOption?)] = []
      let manager = FeedItemsManager(
        sorting: .hot,
        hideReadPosts: false,
        currentCredential: { Self.testCredential },
        rateLimitedUntil: { _, _ in limitedUntil },
        sleepUntil: { _ in
          await withCheckedContinuation { continuation in
            sleepContinuations.append(continuation)
          }
        },
        fetchFn: { after, sorting, _, _, _ in
          requests.append((after, sorting))
          if after == nil, sorting == .hot {
            return .page([post("old", read: false)], "old-cursor")
          }
          if after == nil, sorting == .new {
            return .page([post("new-first", read: false)], "new-cursor")
          }
          return .page([post("new-second", read: false)], nil)
        },
      )

      await manager.reload()
      #expect(ids(manager.entities) == ["old"])

      limitedUntil = Date().addingTimeInterval(60)
      manager.sorting = .new
      await manager.reload(clearItems: false)
      #expect(manager.displayMode == .error(.reload, .rateLimited(until: limitedUntil)))

      limitedUntil = nil
      await manager.loadMore()
      #expect(requests.count == 1)

      for _ in 0 ..< 50 where sleepContinuations.isEmpty {
        try? await Task.sleep(for: .milliseconds(10))
      }
      let continuations = sleepContinuations
      sleepContinuations = []
      continuations.forEach { $0.resume() }
      for _ in 0 ..< 50 where manager.displayMode != .endOfFeed {
        try? await Task.sleep(for: .milliseconds(10))
      }

      #expect(requests.count == 3)
      #expect(requests[1].after == nil)
      #expect(requests[1].sorting == .new)
      #expect(requests[2].after == "new-cursor")
      #expect(requests[2].sorting == .new)
      #expect(ids(manager.entities) == ["new-first", "new-second"])
    }
  }
}
