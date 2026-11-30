import Foundation
import Testing
@testable import HelioKit

struct SubListingSortOptionTests {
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
    let children = SubListingSortOption.controversial(.day).meta.children ?? []
    let values = children.compactMap { $0.valueWithParent as? SubListingSortOption }
    #expect(values == SubListingSortOption.TopListingSortOption.allCases.map { .controversial($0) })
  }

  @Test func searchUsesRedditSearchSorts() {
    let top = RedditAPI.AdvancedPostsSearch(subreddit: "swift", flairs: nil, sortOption: .top(.month), limit: 10)
    #expect(top.sort == "top")
    #expect(top.time == "month")
    let best = RedditAPI.AdvancedPostsSearch(subreddit: "swift", flairs: nil, sortOption: .best, limit: 10)
    #expect(best.sort == "relevance")
    #expect(best.time.isEmpty)
  }
}
