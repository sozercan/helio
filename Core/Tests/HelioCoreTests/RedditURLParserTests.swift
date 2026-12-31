import Foundation
import HelioCore
import Testing

struct RedditURLParserTests {
  @Test func mapsProfilePostsToTheirSubreddit() {
    #expect(parseRedditURL("https://www.reddit.com/user/Example/comments/abc/title/") == .post(id: "abc", subreddit: "u_Example"))
  }

  @Test func parsesShareLinksInsteadOfSubreddits() throws {
    let parsed = parseRedditURL("https://de.reddit.com/r/swift/s/abcXYZ123?utm_source=share")
    #expect(try parsed == .shareLink(url: #require(URL(string: "https://www.reddit.com/r/swift/s/abcXYZ123?utm_source=share"))))

    let userShare = parseRedditURL("https://www.reddit.com/u/placeholder/s/def456")
    #expect(try userShare == .shareLink(url: #require(URL(string: "https://www.reddit.com/u/placeholder/s/def456"))))
  }

  @Test func parsesBareReddItAndGalleryLinks() {
    #expect(parseRedditURL("https://redd.it/abc123") == .post(id: "abc123", subreddit: nil))
    #expect(parseRedditURL("https://www.reddit.com/gallery/xyz789") == .post(id: "xyz789", subreddit: nil))
    #expect(parseRedditURL("https://i.redd.it/abc123.jpg") == .other)
  }

  @Test func parsesCommentsAndYouTubeShorts() {
    #expect(
      parseRedditURL("https://reddit.com/r/swift/comments/post1/title/comm2/")
        == .comment(id: "comm2", postID: "post1", subreddit: "swift"),
    )
    #expect(
      parseRedditURL("https://www.youtube.com/shorts/dQw4w9WgXcQ")
        == .youtube(videoId: "dQw4w9WgXcQ"),
    )
  }

  @Test func unwrapsSearchAndEmailWrappers() {
    let google = "https://www.google.com/url?q=https%3A%2F%2Fwww.reddit.com%2Fr%2Fswift%2Fcomments%2Fabc123%2Ftitle%2F&sa=U"
    #expect(parseRedditURL(google) == .post(id: "abc123", subreddit: "swift"))

    let ddg = "https://duckduckgo.com/l/?uddg=https%3A%2F%2Fwww.reddit.com%2Fr%2Fapple%2F"
    #expect(parseRedditURL(ddg) == .subreddit(name: "apple"))

    let mail = "https://click.redditmail.com/CL0/https:%2F%2Fwww.reddit.com%2Fr%2Fswift%2Fcomments%2Fp1%2Fslug%2Fc1%2F/1/abc"
    #expect(parseRedditURL(mail) == .comment(id: "c1", postID: "p1", subreddit: "swift"))
  }

  @Test func unwrapsBingClickLinks() {
    let target = "https://example.com/news?a=1&b=~~~"
    let encoded = Data(target.utf8).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    #expect(unwrapRedirectWrapperURL("https://www.bing.com/ck/a?!&&p=abc&u=a1\(encoded)&ntb=1") == target)

    let script = Data("javascript:alert(1)".utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
    let unsafe = "https://www.bing.com/ck/a?u=a1\(script)"
    #expect(unwrapRedirectWrapperURL(unsafe) == unsafe)
  }

  @Test func unwrapsAmpLinksWithoutChangingTheirEscapes() {
    #expect(unwrapRedirectWrapperURL("https://www.google.com/amp/s/example.com/what%3F/a%23b") == "https://example.com/what%3F/a%23b")
    #expect(unwrapRedirectWrapperURL("https://www.google.co.uk/amp/example.com/news") == "https://example.com/news")
  }
}
