import Defaults
import Foundation
import Testing
@testable import HelioKit

struct SubListingSortOptionTests {
  @MainActor
  @Test func remembersSortAcrossVisitsOnlyWhenEnabled() throws {
    let previous = Defaults[.SubredditFeedDefSettings]
    defer { Defaults[.SubredditFeedDefSettings] = previous }
    var settings = SubredditFeedDefSettings()
    settings.preferredSort = .hot
    settings.perSubredditSort = true
    settings.subredditSorts[.subreddit("example")] = .new
    Defaults[.SubredditFeedDefSettings] = settings

    let json = #"{"name":"t5_sample","id":"sample","display_name":"Example","url":"/r/Example/","public_description":""}"#
    let community = try Subreddit(data: JSONDecoder().decode(SubredditData.self, from: Data(json.utf8)))
    let byName = Subreddit(name: "EXAMPLE")
    #expect(settings.initialSort(for: community.feed) == .new)
    let manager = FeedItemsManager(sorting: .hot) { _, _, _, _, _ in nil }
    manager.selectSort(.top(.week), for: community.feed)
    #expect(manager.query.sorting == .top(.week))
    #expect(Defaults[.SubredditFeedDefSettings].initialSort(for: byName.feed) == .top(.week))
    #expect(Defaults[.SubredditFeedDefSettings].initialSort(for: .subreddit("other")) == .hot)

    Defaults[.SubredditFeedDefSettings].perSubredditSort = false
    manager.selectSort(.new, for: byName.feed)
    #expect(manager.query.sorting == .new)
    #expect(Defaults[.SubredditFeedDefSettings].initialSort(for: community.feed) == .hot)
    Defaults[.SubredditFeedDefSettings].perSubredditSort = true
    #expect(Defaults[.SubredditFeedDefSettings].initialSort(for: community.feed) == .top(.week))
    manager.selectSort(.controversial(.year), for: byName.feed)
    #expect(Defaults[.SubredditFeedDefSettings].initialSort(for: community.feed) == .controversial(.year))
  }

  @Test func combinedFeedsDoNotSaveSorts() {
    var settings = SubredditFeedDefSettings()
    settings.perSubredditSort = true
    for feed in Feed.builtIn + ["mod", "friends", "one+two", "all-news"].map({ Feed(named: $0) }) {
      #expect(!settings.remembersSort(for: feed))
    }
    #expect(settings.remembersSort(for: .subreddit("home")))
  }

  private func decode(_ json: String) throws -> SubListingSortOption {
    try JSONDecoder().decode(SubListingSortOption.self, from: Data(json.utf8))
  }

  @Test func decodesSortsSavedByEarlierVersions() throws {
    #expect(try decode(#"{"best":{}}"#) == .best)
    #expect(try decode(#"{"hot":{}}"#) == .hot)
    #expect(try decode(#"{"new":{}}"#) == .new)
    #expect(try decode(#"{"top":{"_0":"week"}}"#) == .top(.week))
    #expect(try decode(#"{"controversial":{}}"#) == .controversial(.day))
  }

  @Test func roundTripsEverySort() throws {
    let all: [SubListingSortOption] = [.best, .hot, .new, .rising] + SubListingSortOption.TopListingSortOption.allCases.flatMap { [.top($0), .controversial($0)] }
    for sort in all {
      let data = try JSONEncoder().encode(sort)
      #expect(try JSONDecoder().decode(SubListingSortOption.self, from: data) == sort)
    }
  }

  @Test func encodesTheSameShapeAsEarlierVersions() throws {
    let best = try String(bytes: JSONEncoder().encode(SubListingSortOption.best), encoding: .utf8)
    let top = try String(bytes: JSONEncoder().encode(SubListingSortOption.top(.all)), encoding: .utf8)
    #expect(best == #"{"best":{}}"#)
    #expect(top == #"{"top":{"_0":"all"}}"#)
  }

  @Test func buildsListingEndpoints() {
    #expect(RedditAPI.listingEndpoint(.rising) == "rising.json")
    #expect(RedditAPI.listingEndpoint(.controversial(.week)) == "controversial.json?t=week")
    #expect(RedditAPI.listingEndpoint(.top(.all)) == "top.json?t=all")
  }

  @Test func controversialRangesNestUnderControversial() {
    let values = SubListingSortOption.ranged.first?.option
    #expect(values?(.week) == .controversial(.week))
    #expect(SubListingSortOption.ranged.last?.option(.month) == .top(.month))
  }

  @Test func searchUsesRedditSearchSorts() {
    let top = RedditAPI.AdvancedPostsSearch(flairs: nil, sortOption: .top(.month), limit: 10)
    #expect(top.sort == "top")
    #expect(top.time == "month")
    let best = RedditAPI.AdvancedPostsSearch(flairs: nil, sortOption: .best, limit: 10)
    #expect(best.sort == "relevance")
    #expect(best.time.isEmpty)
  }
}
