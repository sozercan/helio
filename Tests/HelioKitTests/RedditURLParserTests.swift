import Foundation
import Testing
@testable import HelioKit

struct RedditURLParserTests {
  @Test func parsesShareLinksInsteadOfSubreddits() throws {
    let parsed = parseRedditURL("helioapp://reddit.com/r/swift/s/abcXYZ123?utm_source=share")
    #expect(try parsed == .shareLink(url: #require(URL(string: "https://www.reddit.com/r/swift/s/abcXYZ123?utm_source=share"))))

    let userShare = parseRedditURL("https://www.reddit.com/u/placeholder/s/def456")
    #expect(try userShare == .shareLink(url: #require(URL(string: "https://www.reddit.com/u/placeholder/s/def456"))))
  }

  @Test func parsesBareReddItAndGalleryLinks() {
    #expect(parseRedditURL("https://redd.it/abc123") == .post(id: "abc123", subreddit: "all"))
    #expect(parseRedditURL("helioapp://redd.it/abc123") == .post(id: "abc123", subreddit: "all"))
    #expect(parseRedditURL("https://www.reddit.com/gallery/xyz789") == .post(id: "xyz789", subreddit: "all"))
    #expect(parseRedditURL("https://i.redd.it/abc123.jpg") == .other(link: "https://i.redd.it/abc123.jpg"))
  }

  @Test func parsesCommentsAndYouTubeShorts() {
    #expect(
      parseRedditURL("helioapp://reddit.com/r/swift/comments/post1/title/comm2/")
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

  @Test func preservesWwwAndOldHelioAppLinks() {
    #expect(parseRedditURL("helioapp://www.reddit.com/r/swift/comments/abc123/title/") == .post(id: "abc123", subreddit: "swift"))
    #expect(parseRedditURL("helioapp://old.reddit.com/r/swift/") == .subreddit(name: "swift"))
  }
}
