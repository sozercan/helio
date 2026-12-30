import Defaults
import Foundation
import Testing
@testable import HelioKit

@MainActor
@Suite(.serialized)
struct FeedFilteredSubredditTests {
  private static let testCredential = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant")

  private func ids(_ entities: [RedditEntityType]) -> [String] {
    entities.compactMap {
      if case let .post(post) = $0 {
        post.data?.id
      } else {
        nil
      }
    }
  }

  private func post(_ id: String, subreddit: String) -> RedditEntityType {
    let post = Post(id: id)
    post.data = PostData.fixture(id: id, subreddit: subreddit)
    return .post(post)
  }

  @Test func hidesPostsFromFilteredSubreddits() async {
    let manager = FeedItemsManager(
      sorting: nil,
      hideFilteredSubreddits: true,
      filteredSubreddits: { ["pics"] },
      currentCredential: { Self.testCredential },
      fetchFn: { after, _, _, _, _ in
        after == nil ? .page([post("a", subreddit: "Pics"), post("b", subreddit: "swift")], "p2") : .page([], nil)
      },
    )
    await manager.reload()

    #expect(ids(manager.entities) == ["b"])
  }

  @Test func skipsPagesWhosePostsWereAllFiltered() async {
    var requested: [String?] = []
    let manager = FeedItemsManager(
      sorting: nil,
      hideFilteredSubreddits: true,
      filteredSubreddits: { ["pics"] },
      currentCredential: { Self.testCredential },
      fetchFn: { after, _, _, _, _ in
        requested.append(after)
        return after == nil ? .page([post("a", subreddit: "pics")], "p2") : .page([post("b", subreddit: "swift")], "p3")
      },
    )
    await manager.reload()

    #expect(requested == [nil, "p2"])
    #expect(ids(manager.entities) == ["b"])
    #expect(manager.displayMode == .items)
  }

  @Test func tellsAnEmptyListingFromOneHelioEmptied() async {
    func reload(_ pages: [String: PageResult<RedditEntityType>]) async -> FeedItemsManager {
      let manager = FeedItemsManager(
        sorting: nil,
        hideFilteredSubreddits: true,
        filteredSubreddits: { ["pics"] },
        currentCredential: { Self.testCredential },
        fetchFn: { after, _, _, _, _ in pages[after ?? "first"] ?? .page([], nil) },
      )
      await manager.reload()
      #expect(manager.displayMode == .empty)
      return manager
    }
    #expect(await reload(["first": .page([], nil)]).redditSentNothing)
    #expect(await !reload(["first": .page([post("a", subreddit: "pics")], "p2"), "p2": .page([], nil)]).redditSentNothing)
    #expect(await !reload(["first": .success(Page(items: [], after: nil, skipped: 1))]).redditSentNothing)
  }

  @Test func keepsFilteredSubredditsInFeedsThatDontHideThem() async {
    let manager = FeedItemsManager(
      sorting: nil,
      filteredSubreddits: { ["pics"] },
      currentCredential: { Self.testCredential },
      fetchFn: { _, _, _, _, _ in .page([post("a", subreddit: "pics")], nil) },
    )
    await manager.reload()

    #expect(ids(manager.entities) == ["a"])
  }

  @Test func dropsLoadedPostsWhenASubredditIsFiltered() async {
    var filtered: Set<SubredditName> = []
    let manager = FeedItemsManager(
      sorting: nil,
      hideFilteredSubreddits: true,
      filteredSubreddits: { filtered },
      currentCredential: { Self.testCredential },
      fetchFn: { after, _, _, _, _ in
        after == nil ? .page([post("a", subreddit: "pics"), post("b", subreddit: "swift")], "p2") : .page([post("c", subreddit: "swift")], nil)
      },
    )
    await manager.reload()
    #expect(ids(manager.entities) == ["a", "b"])

    filtered = ["pics"]
    await manager.dropFilteredPosts()
    #expect(ids(manager.entities) == ["b"])

    filtered = ["pics", "swift"]
    await manager.dropFilteredPosts()
    #expect(manager.entities.isEmpty)
    #expect(manager.displayMode == .empty)
  }

  @Test func passesTheFilterToFetchersAndKeepsPagingPastPagesTheyHid() async {
    var requested: [String?] = []
    let manager = FeedItemsManager(
      sorting: nil,
      hideFilteredSubreddits: true,
      filteredSubreddits: { ["pics"] },
      currentCredential: { Self.testCredential },
      fetchFn: { after, _, _, _, context in
        requested.append(after)
        let posts: [PostData] = after == nil ? [PostData.fixture(id: "a", subreddit: "pics")] : [PostData.fixture(id: "b", subreddit: "swift")]
        return .success(Page(items: posts, after: after == nil ? "p2" : nil).compactMap { data in
          guard !context.visibility.hides(data) else { return nil }
          let post = Post(id: data.id)
          post.data = data
          return .post(post)
        })
      },
    )
    await manager.reload()

    #expect(requested == [nil, "p2"])
    #expect(ids(manager.entities) == ["b"])
    #expect(manager.displayMode == .endOfFeed)
  }

  @Test func feedsWithoutFilteringPassAnEmptyFilter() async {
    var visibility: PostVisibility?
    let manager = FeedItemsManager(
      sorting: nil,
      filteredSubreddits: { ["pics"] },
      currentCredential: { Self.testCredential },
      fetchFn: { _, _, _, _, context in
        visibility = context.visibility
        return .page([], nil)
      },
    )
    await manager.reload()

    #expect(visibility?.isEmpty == true)
  }
}
