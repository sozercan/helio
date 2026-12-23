import Foundation
import Testing
@testable import HelioKit

@MainActor
@Suite(.serialized)
struct DiscoverFeedTests {
  private static let testCredential = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant")

  private func sub(_ name: String, over18: Bool, joined: Bool = false) throws -> SubredditData {
    try JSONDecoder().decode(SubredditData.self, from: Data(#"{"id": "\#(name)", "name": "t5_\#(name)", "display_name": "\#(name)", "url": "/r/\#(name)/", "public_description": "", "over18": \#(over18), "user_is_subscriber": \#(joined)}"#.utf8))
  }

  private func names(_ entities: [RedditEntityType]) -> [String?] {
    entities.map {
      if case let .subreddit(sub) = $0 {
        sub.data?.display_name
      } else {
        nil
      }
    }
  }

  @Test func showsPopularCommunitiesAsSubredditRows() throws {
    let subs = try [sub("placeholder_a", over18: false), sub("placeholder_nsfw", over18: true)]
    #expect(names(Subreddit.discoverEntities(subs)) == ["placeholder_a", "placeholder_nsfw"])
  }

  @Test func hidesNSFWCommunitiesAndDropsShownOnesWhenNSFWIsFilteredOut() async throws {
    var hideNSFW = false
    let rows = try Subreddit.discoverEntities([sub("placeholder_a", over18: false), sub("placeholder_nsfw", over18: true)])
    let manager = FeedItemsManager(
      sorting: nil,
      hideFilteredContent: true,
      contentFilter: { ContentFilter(ContentFilterDefSettings(hideNSFW: hideNSFW)) },
      currentCredential: { Self.testCredential },
      fetchFn: { _, _, _, _, _ in .page(rows, nil) },
    )
    await manager.reload()
    #expect(names(manager.entities) == ["placeholder_a", "placeholder_nsfw"])

    hideNSFW = true
    await manager.dropFilteredPosts()
    #expect(names(manager.entities) == ["placeholder_a"])

    await manager.reload()
    #expect(names(manager.entities) == ["placeholder_a"])
  }

  @Test func offersNoLayoutsBecauseCommunityRowsHaveOnlyOneLook() {
    #expect(PostLayout.available(for: .discover).isEmpty)
    var settings = SubredditFeedDefSettings()
    settings.layouts[.discover] = .canvas
    #expect(settings.layout(for: .feed(.discover), compactByDefault: false) == .large)
  }

  @Test func leavesOutCommunitiesYouAlreadyJoined() throws {
    let subs = try [sub("placeholder_joined", over18: false, joined: true), sub("placeholder_a", over18: false)]
    #expect(names(Subreddit.discoverEntities(subs)) == ["placeholder_a"])
  }

  @Test func leavesOutRHomeSoItIsntMistakenForTheHomeFeed() throws {
    let subs = try [sub("home", over18: false), sub("placeholder_a", over18: false)]
    #expect(names(Subreddit.discoverEntities(subs)) == ["placeholder_a"])
  }

  @Test func discoverIsABuiltInFeedWithoutSortOrPosting() {
    let discover = Subreddit(.discover)
    #expect(ReadingSessionStore.feedIdentifier(for: .reddit(.subFeed(discover))) == "feed:helioDiscover")
    #expect(discover.feed.isBuiltIn)
    #expect(!SubredditPosts.acceptsPosts(discover))
    #expect(!Feed.discover.isSorted)
  }
}
