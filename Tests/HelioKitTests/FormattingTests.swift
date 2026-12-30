import Foundation
import Testing
@testable import HelioKit

struct FormattingTests {
  @Test func aTimeSlightlyInTheFutureIsNow() {
    let soon = Int(Date().timeIntervalSince1970) + 120
    #expect(timeSince(soon) == "0m")
    #expect(spokenTimeSince(soon) == "0 minutes ago")
  }

  @Test func timesUseTheLargestWholeUnit() {
    let now = Int(Date().timeIntervalSince1970)
    #expect(timeSince(now - 7200) == "2h")
    #expect(timeSince(now - 86400 * 3) == "3d")
    #expect(spokenTimeSince(now - 86400 * 366) == "1 year ago")
  }

  @Test(arguments: [
    (999, "999"), (1_000, "1.0K"), (999_949, "999.9K"), (999_950, "1.0M"), (1_500_000, "1.5M"),
    (999_949_999, "999.9M"), (999_950_000, "1.0B"),
  ])
  func bigNumbersMoveToTheNextUnitWhenTheyRoundUp(number: Int, text: String) {
    #expect(formatBigNumber(number) == text)
  }

  @Test func onlyALeadingWwwIsRemovedFromAHost() throws {
    #expect(try cleanURL(url: #require(URL(string: "https://www.example.com/a"))) == "example.com/a")
    #expect(try cleanURL(url: #require(URL(string: "https://owww.example.com")), showPath: false) == "owww.example.com")
  }

  @Test(arguments: [
    ("https://example.com/a.jpg", true), ("https://example.com/a.JPG?width=10", true), ("HTTP://example.com/a.webp", true),
    ("https://example.com/page?image=a.png", false), ("https://example.com/a.gif", false), ("file:///a.png", false),
  ])
  func anImageLinkIsKnownByItsPath(link: String, isImage: Bool) throws {
    #expect(try isImageUrl(#require(URL(string: link))) == isImage)
  }

  @Test func reportReasonsAreListedOnce() {
    #expect(ReportPostSheet.reasons(["Spam", "Rude", "Spam"]) == ["Spam", "Rude"])
  }
}
