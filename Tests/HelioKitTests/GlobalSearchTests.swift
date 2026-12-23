import Foundation
import Testing
@testable import HelioKit

@MainActor
struct GlobalSearchTests {
  private static let account = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant")

  @Test func submitCoalescesTypingAndHistoryChangesButAllowsRefresh() async {
    var requests: [GlobalSearch.Query] = []
    let search = GlobalSearch(currentCredential: { Self.account }, fetch: { query, _, _ in
      requests.append(query)
      return .page([], nil)
    })
    let query = GlobalSearch.Query(text: "swift", type: .post)
    search.run(.init(text: "s"))
    search.run(query)
    let submitted = search.run(query, trigger: .submit)
    search.run(query)
    await submitted?.value
    await search.run(query, trigger: .submit)?.value
    #expect(requests == [query])
    #expect(search.manager.displayMode == .empty)
    await search.run(query, trigger: .refresh)?.value
    #expect(requests == [query, query])
  }

  @Test func changingCategoryOrClearingTextDiscardsLateResults() async {
    let (started, signal) = AsyncStream.makeStream(of: Void.self)
    var iterator = started.makeAsyncIterator()
    var pending: CheckedContinuation<Void, Never>?
    let search = GlobalSearch(currentCredential: { Self.account }, fetch: { query, _, _ in
      if query.type == .subreddit {
        await withCheckedContinuation { continuation in
          pending = continuation
          signal.yield(())
        }
        return .page([.subreddit(Subreddit(id: "old"))], nil)
      }
      return .page([.user(User(id: "new"))], nil)
    })
    let old = search.run(.init(text: "same"), trigger: .submit)
    _ = await iterator.next()
    await search.run(.init(text: "same", type: .user), trigger: .submit)?.value
    pending?.resume()
    await old?.value
    #expect(search.manager.entities.map(\.id) == ["new"])

    let other = search.run(.init(text: "other"), trigger: .submit)
    _ = await iterator.next()
    search.run(.init(text: "  "))
    pending?.resume()
    await other?.value
    #expect(search.manager.entities.isEmpty)
    #expect(!search.manager.initialLoadStarted)
  }

  @Test func postSearchSkipsFilteredPagesAndResumesFromTheLastCursor() async {
    var cursors: [String?] = []
    let filter = ContentFilter(ContentFilterDefSettings(keywords: ["spoiler"]))
    let search = GlobalSearch(currentCredential: { Self.account }, contentFilter: { filter }, fetch: { query, cursor, _ in
      cursors.append(cursor)
      #expect(query.text == "test")
      guard let cursor else {
        let hidden = Post(id: "hidden")
        hidden.data = PostData.fixture(id: "hidden", title: "Spoiler")
        return .page([.post(hidden)], "next")
      }
      #expect(cursor == "next")
      return .page([.post(Post(id: "visible"))], nil)
    })
    await search.run(.init(text: "test", type: .post), trigger: .submit)?.value
    #expect(cursors == [nil, "next"])
    #expect(search.posts.map(\.id) == ["visible"])
    #expect(search.manager.displayMode == .endOfFeed)
  }

  @Test func failedSearchCanRetryAndFiltersPosts() async {
    var requests = 0
    let filter = ContentFilter(ContentFilterDefSettings(keywords: ["spoiler"]))
    let search = GlobalSearch(currentCredential: { Self.account }, contentFilter: { filter }, fetch: { _, _, context in
      requests += 1
      guard requests > 1 else { return .failed }
      let hidden = Post(id: "hidden")
      hidden.data = PostData.fixture(id: "hidden", title: "Spoiler")
      let visible = Post(id: "visible")
      visible.data = PostData.fixture(id: "visible", title: "Visible")
      #expect(context.visibility.hides(PostData.fixture(id: "hidden", title: "Spoiler")))
      return .page([.post(hidden), .post(visible)], nil)
    })
    await search.run(.init(text: "test", type: .post), trigger: .submit)?.value
    #expect(search.manager.displayMode == .error(.reload, .network(nil)))
    await search.manager.retry()
    #expect(search.posts.map(\.id) == ["visible"])
    #expect(search.manager.displayMode == .endOfFeed)
  }

  @Test func delayedSearchCannotRunUnderAnotherAccount() async {
    var account = Self.account
    var requested = false
    let search = GlobalSearch(currentCredential: { account }, fetch: { _, _, _ in
      requested = true
      return .page([], nil)
    })
    let pending = search.run(.init(text: "test"), trigger: .submit)
    account = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "other-placeholder-grant")
    await pending?.value
    #expect(!requested)
  }

  @Test func pagingKeepsTheQueryAndRetryResumesItsCursor() async {
    var calls: [String?] = []
    let search = GlobalSearch(currentCredential: { Self.account }, fetch: { query, cursor, _ in
      calls.append(cursor)
      #expect(query.type == .post)
      if query.sorting == .new {
        return .page([.post(Post(id: "latest"))], nil)
      }
      #expect(query.sorting == .top(.week))
      if cursor == nil {
        return .page([.post(Post(id: "first"))], "next")
      }
      if calls.count == 2 {
        return .failed
      }
      return .page([.post(Post(id: "first")), .post(Post(id: "second"))], "next")
    })
    let query = GlobalSearch.Query(text: "test", type: .post, sorting: .top(.week))
    await search.run(query, trigger: .submit)?.value
    await search.manager.loadMore()
    #expect(search.manager.displayMode == .error(.page, .network(nil)))
    #expect(search.posts.map(\.id) == ["first"])
    await search.manager.retry()
    #expect(search.posts.map(\.id) == ["first", "second"])
    #expect(search.manager.displayMode == .endOfFeed)
    await search.run(.init(text: "test", type: .post, sorting: .new), trigger: .submit)?.value
    #expect(search.posts.map(\.id) == ["latest"])
    #expect(calls == [nil, "next", "next", nil])
  }

  @Test func filteredPagesCanContinueWithoutVisibleRows() async {
    var calls = 0
    let search = GlobalSearch(currentCredential: { Self.account }, fetch: { _, _, _ in
      calls += 1
      if calls <= 6 {
        return .success(Page(items: [], after: "cursor-\(calls)", leftOut: 1))
      }
      return .page([.user(User(id: "visible"))], nil)
    })
    await search.run(.init(text: "sample", type: .user), trigger: .submit)?.value
    #expect(search.manager.displayMode == .onlyHiddenPosts)
    #expect(search.manager.entities.isEmpty)
    await search.manager.loadMore()
    #expect(search.manager.entities.map(\.id) == ["visible"])
    #expect(search.manager.displayMode == .endOfFeed)
  }

  @Test func searchOrdersUseRedditSortAndTimeParameters() {
    typealias Order = SearchSortMenu.Order
    for order in Order.allCases {
      let payload = RedditAPI.AdvancedPostsSearch(after: "next", subreddit: "all", flairs: nil, searchQuery: "term", sortOption: order.option(.month))
      #expect(payload.sort == order.rawValue)
      #expect(payload.after == "next")
      #expect(payload.time == (order == .top || order == .relevance ? "month" : ""))
    }
    #expect(Order.relevance.option(.all) == .best)
    #expect(Order.top.option(.hour) == .top(.hour))
  }
}
