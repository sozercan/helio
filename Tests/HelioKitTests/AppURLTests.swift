import Foundation
import HelioCore
import Testing
@testable import HelioKit

struct AppURLTests {
  private func link(_ string: String) throws -> AppURL? {
    try AppURL(#require(URL(string: string)))
  }

  @Test(arguments: [
    "helioapp://reddit.com/r/swift/comments/abc123/title/",
    "helioapp://www.reddit.com/r/swift/comments/abc123/title/?sort=new#c1",
    "helioapp://old.reddit.com/r/swift/comments/abc123/title/",
    "helioapp://np.reddit.com/r/swift/comments/abc123/title/",
    "helioapp://https://www.reddit.com/r/swift/comments/abc123/title/",
    "helioapp://r/swift/comments/abc123",
    "helioapp:///r/swift/comments/abc123",
    "https://www.reddit.com/r/swift/comments/abc123/title/",
    "http://old.reddit.com/r/swift/comments/abc123/title/",
    "https://www.google.com/url?q=https%3A%2F%2Fwww.reddit.com%2Fr%2Fswift%2Fcomments%2Fabc123%2Ftitle%2F&sa=U",
  ])
  func everyShapeOfAPostLinkOpensThePost(_ string: String) throws {
    #expect(try link(string) == .reddit(.post(id: "abc123", subreddit: "swift")))
  }

  @Test func opensRedditRoutes() throws {
    #expect(try link("helioapp://r/home") == .reddit(.subreddit(name: "home")))
    #expect(try link("helioapp:///r/swift") == .reddit(.subreddit(name: "swift")))
    #expect(try link("helioapp://old.reddit.com/r/swift/") == .reddit(.subreddit(name: "swift")))
    #expect(try link("helioapp://u/placeholder_user") == .reddit(.user(username: "placeholder_user")))
    #expect(try link("helioapp:///u/placeholder_user") == .reddit(.user(username: "placeholder_user")))
    #expect(try link("helioapp://redd.it/abc123") == .reddit(.post(id: "abc123", subreddit: nil)))
    #expect(try link("helioapp://www.redd.it/abc123") == .reddit(.post(id: "abc123", subreddit: nil)))
    let share = try #require(URL(string: "https://www.reddit.com/r/swift/s/shareToken?utm_source=share"))
    #expect(try link("helioapp://reddit.com/r/swift/s/shareToken?utm_source=share") == .reddit(.shareLink(url: share)))
  }

  @Test func webLinksKeepTheirAddress() throws {
    for (string, expected) in [
      ("http://example.com/article?q=one#section", "http://example.com/article?q=one#section"),
      ("https://www.reddit.com/r/swift/wiki/index?q=one", "https://www.reddit.com/r/swift/wiki/index?q=one"),
      ("https://www.youtube.com/watch?v=abc", "https://www.youtube.com/watch?v=abc"),
      ("mailto:someone@example.com", "mailto:someone@example.com"),
      ("helioapp://example.com/a%20b?q=x%2By#one", "https://example.com/a%20b?q=x%2By#one"),
      ("helioapp://intranet/article", "https://intranet/article"),
      ("helioapp://[2001:db8::1]:8443/article?q=one#section", "https://[2001:db8::1]:8443/article?q=one#section"),
      ("helioapp://example.com/pic.jpg", "https://example.com/pic.jpg"),
      ("helioapp://reddit.com/r/swift/wiki/index?q=one#section", "https://reddit.com/r/swift/wiki/index?q=one#section"),
      ("helioapp://reddit.com/", "https://reddit.com/"),
      ("helioapp://http://example.com/article", "http://example.com/article"),
    ] {
      let target = try #require(URL(string: expected))
      #expect(try link(string) == .web(target), "\(string)")
    }
    #expect(try link("helioapp:///article") == nil)
  }

  @Test func aCredentialHandoffIsNeverAWebPage() throws {
    #expect(try link("helioapp://?appID=placeholder-id&appSecret=placeholder-secret") == .credential(appID: "placeholder-id", appSecret: "placeholder-secret"))
    #expect(try link("helioapp://?appID=placeholder-id&appSecret=") == .credential(appID: "placeholder-id", appSecret: ""))
    #expect(try link("helioapp://example.com/?appSecret=placeholder-secret") == nil)
    #expect(try link("helioapp://?appID=placeholder-id") == nil)
    #expect(try link("helioapp://auth-success?state=s&code=placeholder-code") == nil)
  }

  @Test func onlyThemeFilesImportAsThemes() throws {
    for name in ["Placeholder.helio", "Placeholder.zip", "Placeholder Theme.ZIP"] {
      let file = URL.temporaryDirectory.appending(path: name)
      #expect(AppURL(file) == .themeFile(file))
    }
    #expect(AppURL(URL.temporaryDirectory.appending(path: "notes.txt")) == nil)
    let download = try #require(URL(string: "https://example.com/theme.zip"))
    #expect(AppURL(download) == .web(download))
  }

  @Test func aLinkWithoutItsSubredditKeepsItUnknown() throws {
    for target in [RedditURLType.post(id: "abc123", subreddit: nil), .comment(id: "def456", postID: "abc123", subreddit: nil), .comment(id: "def456", postID: "abc123", subreddit: "swift")] {
      let url = try #require(target.webURL)
      #expect(parseRedditURL(url.absoluteString) == target)
    }
  }

  @MainActor
  @Test func aCredentialLinkOnlyOpensTheEditor() throws {
    let nav = Nav()
    let credentialLink = try #require(try link("helioapp://?appID=placeholder-id&appSecret=placeholder-secret"))
    nav.openIncoming(credentialLink)
    guard case let .editingCredential(draft) = nav.presentingSheet else {
      Issue.record("expected the credential editor")
      return
    }
    #expect(draft.app.id == "placeholder-id")
    #expect(draft.app.secret == "placeholder-secret")
    #expect(nav[.posts].fullPath.isEmpty)
  }

  @Test func markdownKeepsHTTPLinks() {
    #expect(MarkdownUtil.formatForMarkdown("[docs](http://example.com/a)") == "[docs](http://example.com/a)")
    #expect(MarkdownUtil.formatForMarkdown("see http://example.com/a") == "see [http://example.com/a](http://example.com/a)")
    #expect(MarkdownUtil.formatForMarkdown("http://example.com/a.png") == "[![http://example.com/a.png](http://example.com/a.png)](http://example.com/a.png)")
  }
}
