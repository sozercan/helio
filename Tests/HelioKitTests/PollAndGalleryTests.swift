import CoreGraphics
import Foundation
import Nuke
import Testing
@testable import HelioKit

struct PollAndGalleryTests {
  private func poll(_ votes: [Int?], total: Int? = nil, end: Double? = nil, selection: String? = nil) -> PollData {
    PollData(
      options: votes.enumerated().map { PollOption(id: "\($0.offset)", text: "Option", vote_count: $0.element) },
      total_vote_count: total,
      voting_end_timestamp: end,
      user_selection: selection,
      is_prediction: nil,
    )
  }

  @Test func pollTotalsComeFromRedditOrTheOptions() {
    #expect(poll([3, 1], total: 10).totalVotes == 10)
    #expect(poll([3, 1, nil]).totalVotes == 4)
    #expect(poll([3, 1], total: -1).totalVotes == 4)
    #expect(poll([]).totalVotes == 0)
  }

  @Test func pollPercentagesStayBetweenZeroAndAHundred() {
    let thirds = poll([1, 2, nil, 0])
    #expect(thirds.normalizedOptions.map(thirds.percentage) == [33, 67, 0, 0])
    let inconsistent = poll([9], total: 3)
    #expect(inconsistent.percentage(for: inconsistent.normalizedOptions[0]) == 100)
    let noVotes = poll([0, 0])
    #expect(noVotes.normalizedOptions.map(noVotes.percentage) == [0, 0])
  }

  @Test func pollEndDatesReadSecondsAndMilliseconds() {
    let end = Date(timeIntervalSince1970: 1_700_000_000)
    #expect(poll([1], end: 1_700_000_000).endDate == end)
    #expect(poll([1], end: 1_700_000_000_000).endDate == end)
    #expect(poll([1], end: 0).endDate == nil)
    #expect(poll([1], end: 1_700_000_000).isClosed(now: end))
    #expect(!poll([1], end: 1_700_000_000).isClosed(now: end.addingTimeInterval(-1)))
    #expect(!poll([1]).isClosed(now: end))
  }

  @Test func pollResultsShowOnceTheyAreKnown() {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    #expect(!poll([nil, nil], end: 1_700_000_001).showsVoteBreakdown(now: now))
    #expect(poll([nil, nil], end: 1_700_000_000).showsVoteBreakdown(now: now))
    #expect(poll([nil, nil], selection: "0").showsVoteBreakdown(now: now))
    #expect(poll([1, nil]).showsVoteBreakdown(now: now))
  }

  @Test(arguments: [(1, 1), (4, 4), (5, 3), (20, 3)]) func galleriesShowUpToFourThumbnails(count: Int, shown: Int) throws {
    let url = try #require(URL(string: "https://example.com/image.png"))
    let images = Array(repeating: ImgExtracted(url: url, size: .square, request: ImageRequest(url: url)), count: count)
    #expect(ImageMediaPost.thumbnails(in: images, compact: false).count == shown)
    #expect(ImageMediaPost.thumbnails(in: images, compact: true).count == 1)
  }

  @Test func interpolationMapsAndClampsTheRange() {
    #expect(interpolatorBuilder([0, 100], value: 25)([0, 1], false) == 0.25)
    #expect(interpolatorBuilder([0, 100], value: 25)([1, 0], false) == 0.75)
    #expect(interpolatorBuilder([0, 100], value: 500)([1, 0], false) == 0)
    #expect(interpolatorBuilder([0, 100], value: -500)([1, 0], false) == 1)
  }

  @Test func interpolationSlowsPastTheRangeWhenExtrapolating() {
    #expect(interpolatorBuilder([0, 100], value: 200)([0, 1], true) == 1.25)
    #expect(interpolatorBuilder([0, 100], value: 100)([0, 1], true) == 1)
  }
}
