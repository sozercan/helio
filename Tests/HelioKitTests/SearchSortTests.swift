import Defaults
import Foundation
import Testing
@testable import HelioKit

struct SearchSortTests {
  private func decode(_ json: String) throws -> SearchSort {
    try JSONDecoder().decode(SearchSort.self, from: Data(json.utf8))
  }

  @Test func readsSortsSavedAsFeedSorts() throws {
    #expect(try decode(#"{"best":{}}"#) == .relevance(.all))
    #expect(try decode(#"{"controversial":{"_0":"week"}}"#) == .relevance(.week))
    #expect(try decode(#"{"rising":{}}"#) == .hot)
    #expect(try decode(#"{"top":{"_0":"year"}}"#) == .top(.year))
  }

  @Test func keepsTheSavedShapeEarlierVersionsRead() throws {
    for order in SearchSort.Order.allCases {
      for range in SearchSort.TimeRange.allCases {
        let sort = SearchSort(order, range: range)
        let data = try JSONEncoder().encode(sort)
        #expect(try JSONDecoder().decode(SearchSort.self, from: data) == sort)
        #expect(throws: Never.self) { try JSONDecoder().decode(SubListingSortOption.self, from: data) }
      }
    }
  }

  @Test func searchesSendRedditsSortAndTimeParameters() {
    for order in SearchSort.Order.allCases {
      let payload = RedditAPI.AdvancedPostsSearch(after: "next", query: FeedQuery(text: "term"), sort: SearchSort(order, range: .month))
      #expect(payload.sort == order.rawValue)
      #expect(payload.after == "next")
      #expect(payload.time == (order == .top || order == .relevance ? "month" : ""))
    }
  }

  @Test func aFlairNarrowsTheSearchInsteadOfWideningIt() {
    #expect(FeedQuery(text: "cats OR dogs", flair: "News").redditQuery == #"flair:"News" AND (cats OR dogs)"#)
    #expect(FeedQuery(flair: "News").redditQuery == #"flair:"News""#)
    #expect(FeedQuery(text: "cats").redditQuery == "cats")
    #expect(FeedQuery().redditQuery == "*")
  }

  @MainActor
  @Test func searchingInAFeedUsesTheDefaultSearchSortAndLeavesTheFeedsSortAlone() {
    let manager = FeedItemsManager(sorting: .rising, defaultSearchSort: { .top(.year) }, fetchFn: { _, _, _, _, _ in .failed })
    #expect(manager.query.search == nil)
    manager.searchQuery.setNow("cats")
    #expect(manager.query.search == FeedQuery(text: "cats"))
    #expect(manager.query.searchSort == .top(.year))
    manager.searchSort = .new
    #expect(manager.query.searchSort == .new)
    #expect(manager.sorting == .rising)
    manager.searchQuery.setNow("")
    #expect(manager.query == .init(sorting: .rising, search: nil, searchSort: .relevance(.all)))
  }

  @MainActor
  @Test func filteringByFlairKeepsTheOrderClosestToTheFeeds() {
    let manager = FeedItemsManager(sorting: .top(.week), defaultSearchSort: { .new }, fetchFn: { _, _, _, _, _ in .failed })
    manager.selectedFilter = ShallowCachedFilter(subID: "apple", text: "News", rawType: "flair")
    #expect(manager.query.search == FeedQuery(flair: "News"))
    #expect(manager.query.searchSort == .top(.week))
    manager.searchQuery.setNow("cats")
    #expect(manager.query.search == FeedQuery(text: "cats", flair: "News"))
    #expect(manager.query.searchSort == .new)
  }

  @Test func theMenuOffersOnlySearchSorts() {
    var picked: SearchSort?
    guard case let .menu(entries) = ScreenAction.sortSearch(.top(.week), set: { picked = $0 }).content else {
      Issue.record("expected a menu")
      return
    }
    let titles = entries.compactMap { entry -> String? in
      if case let .choice(title, _, _, _) = entry {
        title
      } else {
        nil
      }
    }
    #expect(titles == SearchSort.Order.allCases.map(\.label))
    if case let .choice(_, _, _, select) = entries[0] {
      select()
    }
    #expect(picked == .relevance(.week))
  }
}
