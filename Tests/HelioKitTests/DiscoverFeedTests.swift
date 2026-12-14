import Foundation
import Testing
@testable import HelioKit

@MainActor
struct DiscoverFeedTests {
  private func sub(_ name: String, over18: Bool, joined: Bool = false) throws -> SubredditData {
    try JSONDecoder().decode(SubredditData.self, from: Data(#"{"id": "\#(name)", "name": "t5_\#(name)", "display_name": "\#(name)", "url": "/r/\#(name)/", "public_description": "", "over18": \#(over18), "user_is_subscriber": \#(joined)}"#.utf8))
  }

  private func names(_ entities: [RedditEntityType]) -> [String?] {
    entities.map {
      if case let .subreddit(sub) = $0 { sub.data?.display_name } else { nil }
    }
  }

  @Test func showsPopularCommunitiesAsSubredditRows() throws {
    let subs = try [sub("placeholder_a", over18: false), sub("placeholder_nsfw", over18: true)]
    #expect(names(Subreddit.discoverEntities(subs, hideNSFW: false)) == ["placeholder_a", "placeholder_nsfw"])
  }

  @Test func hidesNSFWCommunitiesWhenNSFWIsFilteredOut() throws {
    let subs = try [sub("placeholder_a", over18: false), sub("placeholder_nsfw", over18: true)]
    #expect(names(Subreddit.discoverEntities(subs, hideNSFW: true)) == ["placeholder_a"])
  }

  @Test func leavesOutCommunitiesYouAlreadyJoined() throws {
    let subs = try [sub("placeholder_joined", over18: false, joined: true), sub("placeholder_a", over18: false)]
    #expect(names(Subreddit.discoverEntities(subs, hideNSFW: false)) == ["placeholder_a"])
  }

  @Test func leavesOutRHomeSoItIsntMistakenForTheHomeFeed() throws {
    let subs = try [sub("home", over18: false), sub("placeholder_a", over18: false)]
    #expect(names(Subreddit.discoverEntities(subs, hideNSFW: false)) == ["placeholder_a"])
  }

  @Test func discoverIsABuiltInFeedWithoutSortOrPosting() {
    let discover = Subreddit(id: discoverKeyword)
    #expect(Router.NavDest.reddit(.subFeed(discover)).subredditFeedName == "feed:\(discoverKeyword)")
    #expect(discover.isFeed)
    #expect(!SubredditPosts.acceptsPosts(discover))
    #expect(SubredditPosts.unsortedFeedIDs.contains(discoverKeyword))
  }
}
