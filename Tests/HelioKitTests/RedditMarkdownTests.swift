import Foundation
import Testing
@testable import HelioKit

struct RedditMarkdownTests {
  @Test(arguments: [
    (">!the butler!< did it", "■ did it"),
    ("&gt;!the butler!&lt; did it", "■ did it"),
    ("before >!two\nlines!< after", "before ■ after"),
    ("use `>!value!<` for >!this!<", "use `>!value!<` for ■"),
    ("> a quote! and 1 < 2", "> a quote! and 1 < 2"),
    ("**bold** text", "**bold** text"),
  ])
  func excerptsHideSpoilers(source: String, excerpt: String) {
    #expect(RedditMarkdown(source).excerpt == excerpt)
    #expect(String(RedditMarkdown(source).inlineExcerpt.characters).contains("butler") == false)
  }

  @Test func staysAPlainStringInJSON() throws {
    let json = Data(#"["hello >!there!<"]"#.utf8)
    let decoded = try JSONDecoder().decode([RedditMarkdown].self, from: json)
    #expect(decoded == ["hello >!there!<"])
    #expect(try JSONDecoder().decode([String].self, from: JSONEncoder().encode(decoded)) == ["hello >!there!<"])
  }

  @Test func inboxNotificationsHideSpoilers() throws {
    let message = try JSONDecoder().decode(MessageData.self, from: Data(#"{"id": "a", "name": "t1_a", "body": "so >!the butler!< did it"}"#.utf8))
    #expect(InboxNotificationPlan.body(for: message) == "so ■ did it")
  }
}
