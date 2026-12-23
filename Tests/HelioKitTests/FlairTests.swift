import Foundation
import Testing
@testable import HelioKit

struct FlairTests {
  @Test func readsTextAndEmojiInOrder() throws {
    let json = """
    {
      "id": "abc", "author": "someone", "body": "",
      "author_flair_text": ":apple: iPhone 16 Pro :bad: :unknown:",
      "author_flair_richtext": [
        { "a": ":apple:", "e": "emoji", "u": "https://emoji.redditmedia.com/apple.png" },
        { "e": "text", "t": " iPhone 16 Pro " },
        { "a": ":bad:", "e": "emoji", "u": "javascript:alert(1)" }
      ]
    }
    """
    let comment = try JSONDecoder().decode(CommentData.self, from: Data(json.utf8))
    let flair = try #require(comment.badgeKit.userFlair)
    #expect(try flair.segments == [.emoji(name: "apple", url: #require(URL(string: "https://emoji.redditmedia.com/apple.png"))), .text("iPhone 16 Pro")])
  }

  @Test(arguments: [
    ("Moderator", "Moderator"),
    (":star: VIP :rocket:", "VIP"),
    ("🎉🎉🎉 News :rocket:", "🎉🎉🎉 News"),
    ("Ratio 3:2 or 4:1", "Ratio 3:2 or 4:1"),
    (":only_emoji:", nil),
    ("   ", nil),
    (nil, nil),
  ] as [(String?, String?)])
  func titlesReadAndDrawTheFlairWithoutEmojiNames(raw: String?, text: String?) {
    var data = postSampleData
    data.link_flair_text = raw
    #expect(data.linkFlair?.text == text)
    #expect(Post.extractFlairData(data: data)?.label == text)
    #expect(postTitleAccessibilityLabel(data).hasSuffix(text ?? data.title))
  }
}
