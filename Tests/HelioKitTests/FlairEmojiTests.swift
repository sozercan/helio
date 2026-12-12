import Foundation
import Testing
@testable import HelioKit

struct FlairEmojiTests {
  @Test func parsesTextAndEmojiSegmentsInOrder() {
    let segments = FlairParser.parse(":apple: iPhone 16 Pro :rocket:")
    #expect(segments == [.emoji("apple"), .text("iPhone 16 Pro"), .emoji("rocket")])
    #expect(FlairParser.emojiNames(in: ":apple: iPhone 16 Pro :rocket:") == ["apple", "rocket"])
    #expect(FlairParser.containsEmojiTokens(":apple: iPhone 16 Pro :rocket:"))
  }

  @Test func parsesPlainTextWithoutEmojiTokens() {
    #expect(FlairParser.parse("Moderator") == [.text("Moderator")])
    #expect(FlairParser.emojiNames(in: "Moderator").isEmpty)
    #expect(!FlairParser.containsEmojiTokens("Moderator"))
    #expect(FlairParser.parse(nil).isEmpty)
    #expect(FlairParser.parse("   ").isEmpty)
  }

  @Test func preservesFallbackStrippingForPlainFlairHelpers() {
    #expect(flairWithoutEmojis(str: ":star: VIP :rocket:") == ["VIP"])
    #expect(flairWithoutEmojis(str: ":only_emoji:") == [])
    #expect(flairWithoutEmojis(str: nil) == nil)
  }

  @Test func readsEmojiURLsFromFlairRichtext() throws {
    let json = """
    {
      "id": "abc",
      "author_flair_text": ":apple: iPhone :bad:",
      "author_flair_richtext": [
        { "a": ":apple:", "e": "emoji", "u": "https://emoji.redditmedia.com/apple.png" },
        { "e": "text", "t": " iPhone " },
        { "a": ":bad:", "e": "emoji", "u": "javascript:alert(1)" }
      ]
    }
    """
    let comment = try JSONDecoder().decode(CommentData.self, from: Data(json.utf8))
    let urls = comment.badgeKit.userFlairEmojis
    #expect(try urls == ["apple": #require(URL(string: "https://emoji.redditmedia.com/apple.png"))])
    #expect(FlairParser.emojiURLs(in: nil).isEmpty)
  }
}
