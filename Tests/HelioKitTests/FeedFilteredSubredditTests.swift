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
    let manager = FeedItemsManager<SubListingSortOption>(
      sorting: nil,
      hideFilteredSubreddits: true,
      filteredSubreddits: { ["pics"] },
      currentCredential: { Self.testCredential },
      fetchFn: { after, _, _, _, _ in
        after == nil ? ([post("a", subreddit: "Pics"), post("b", subreddit: "swift")], "p2") : ([], nil)
      },
    )
    await manager.reload()

    #expect(ids(manager.entities) == ["b"])
  }

  @Test func skipsPagesWhosePostsWereAllFiltered() async {
    var requested: [String?] = []
    let manager = FeedItemsManager<SubListingSortOption>(
      sorting: nil,
      hideFilteredSubreddits: true,
      filteredSubreddits: { ["pics"] },
      currentCredential: { Self.testCredential },
      fetchFn: { after, _, _, _, _ in
        requested.append(after)
        return after == nil ? ([post("a", subreddit: "pics")], "p2") : ([post("b", subreddit: "swift")], "p3")
      },
    )
    await manager.reload()

    #expect(requested == [nil, "p2"])
    #expect(ids(manager.entities) == ["b"])
    #expect(manager.displayMode == .items)
  }

  @Test func keepsFilteredSubredditsInFeedsThatDontHideThem() async {
    let manager = FeedItemsManager<SubListingSortOption>(
      sorting: nil,
      filteredSubreddits: { ["pics"] },
      currentCredential: { Self.testCredential },
      fetchFn: { _, _, _, _, _ in ([post("a", subreddit: "pics")], nil) },
    )
    await manager.reload()

    #expect(ids(manager.entities) == ["a"])
  }

  @Test func dropsLoadedPostsWhenASubredditIsFiltered() async {
    var filtered: Set<String> = []
    let manager = FeedItemsManager<SubListingSortOption>(
      sorting: nil,
      hideFilteredSubreddits: true,
      filteredSubreddits: { filtered },
      currentCredential: { Self.testCredential },
      fetchFn: { after, _, _, _, _ in
        after == nil ? ([post("a", subreddit: "pics"), post("b", subreddit: "swift")], "p2") : ([post("c", subreddit: "swift")], nil)
      },
    )
    await manager.reload()
    #expect(ids(manager.entities) == ["a", "b"])

    filtered = ["pics"]
    await manager.dropFilteredSubreddits()
    #expect(ids(manager.entities) == ["b"])

    filtered = ["pics", "swift"]
    await manager.dropFilteredSubreddits()
    #expect(manager.entities.isEmpty)
    #expect(manager.displayMode == .empty)
  }

  @Test func passesTheFilterToFetchersAndKeepsPagingPastPagesTheyHid() async {
    var requested: [String?] = []
    let manager = FeedItemsManager<SubListingSortOption>(
      sorting: nil,
      hideFilteredSubreddits: true,
      filteredSubreddits: { ["pics"] },
      currentCredential: { Self.testCredential },
      fetchFn: { after, _, _, _, context in
        requested.append(after)
        let page: [PostData] = after == nil ? [PostData.fixture(id: "a", subreddit: "pics")] : [PostData.fixture(id: "b", subreddit: "swift")]
        let shown = context.visibility.visible(page).map { data -> RedditEntityType in
          let post = Post(id: data.id)
          post.data = data
          return .post(post)
        }
        return (shown, after == nil ? "p2" : nil)
      },
    )
    await manager.reload()

    #expect(requested == [nil, "p2"])
    #expect(ids(manager.entities) == ["b"])
    #expect(manager.displayMode == .endOfFeed)
  }

  @Test func feedsWithoutFilteringPassAnEmptyFilter() async {
    var visibility: PostVisibility?
    let manager = FeedItemsManager<SubListingSortOption>(
      sorting: nil,
      filteredSubreddits: { ["pics"] },
      currentCredential: { Self.testCredential },
      fetchFn: { _, _, _, _, context in
        visibility = context.visibility
        return ([], nil)
      },
    )
    await manager.reload()

    #expect(visibility?.isEmpty == true)
  }
}
