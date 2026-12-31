import Testing
@testable import HelioKit

struct MarkdownPlainTextTests {
  @Test func passesUnicodeAndStandardMarkdownThroughToTheParser() {
    let text = "Cafe\u{301} ☕️ _東京_ and `code`"
    #expect(MarkdownUtil.formatForMarkdown(text).utf8.elementsEqual(text.utf8))
    #expect(RedditMarkdown(text).plainText == "Cafe\u{301} ☕️ 東京 and code")
  }

  @Test func copiesTheWordsTheReaderSees() {
    let text = "**Bold** and *italic* with [a link](https://example.com) and >!a secret!<\n\n> quoted"
    #expect(RedditMarkdown(text).plainText == "Bold and italic with a link and a secret\n\nquoted")
  }
}
