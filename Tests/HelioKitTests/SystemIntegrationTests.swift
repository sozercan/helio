import CoreSpotlight
import Testing
@testable import HelioKit

struct SystemIntegrationTests {
  @Test func roundTripsSpotlightIdentifiers() {
    let id = SpotlightIndex.identifier(for: "Swift")
    #expect(id == "subreddit:swift")
    #expect(SpotlightIndex.subreddit(from: id) == "swift")
    #expect(SpotlightIndex.subreddit(from: "post:abc") == nil)
    #expect(SpotlightIndex.subreddit(from: "subreddit:") == nil)
  }

  @Test func indexesEachSubredditOnce() {
    let items = SpotlightIndex.items(for: ["swift", "swift", " ", "apple"])
    #expect(items.map(\.uniqueIdentifier) == ["subreddit:apple", "subreddit:swift"])
    #expect(items.first?.attributeSet.title == "r/apple")
    #expect(items.allSatisfy { $0.domainIdentifier == SpotlightIndex.domain })
  }
}
