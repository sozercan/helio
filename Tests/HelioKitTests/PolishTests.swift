import Foundation
import Testing
@testable import HelioKit

struct PolishTests {
  @Test func buildsMultiPathsAndNames() {
    #expect(RedditAPI.multiPath(owner: "someone", name: "tech") == "/user/someone/m/tech")
    #expect(RedditAPI.multiName(from: "My Tech News!") == "mytechnews")
    #expect(RedditAPI.multiName(from: "   ").isEmpty)
    #expect(RedditAPI.multiName(from: String(repeating: "a", count: 80)).count == 50)
  }

  @Test func decodesWikiPages() throws {
    let response = try JSONDecoder().decode(RedditAPI.WikiPageResponse.self, from: Data(##"{"kind":"wikipage","data":{"content_md":"# Welcome"}}"##.utf8))
    #expect(response.data?.content_md == "# Welcome")
  }

  @Test func tellsAMissingWikiFromALoadFailure() {
    #expect(RedditAPI.wikiResult(content: "# Hi", statusCode: nil) == .page("# Hi"))
    #expect(RedditAPI.wikiResult(content: "  ", statusCode: nil) == .unavailable)
    #expect(RedditAPI.wikiResult(content: nil, statusCode: 404) == .unavailable)
    #expect(RedditAPI.wikiResult(content: nil, statusCode: 403) == .unavailable)
    #expect(RedditAPI.wikiResult(content: nil, statusCode: 500) == .failed)
    #expect(RedditAPI.wikiResult(content: nil, statusCode: nil) == .failed)
  }

  @Test func letsYouEditOnlyYourOwnMultis() {
    #expect(RedditAPI.canEditMulti(path: "/user/Someone/m/tech", userName: "someone"))
    #expect(!RedditAPI.canEditMulti(path: "/user/other/m/tech", userName: "someone"))
    #expect(!RedditAPI.canEditMulti(path: "/user/someone/m/tech", userName: nil))
  }

  @Test func makesWikiLinksAbsolute() {
    let markdown = "[FAQ](faq) and [rules](/r/swift/about/rules) and [site](https://swift.org) and [top](#top)"
    let result = SubredditWikiTab.absolutizingLinks(in: markdown, subreddit: "swift")
    #expect(result.contains("[FAQ](https://www.reddit.com/r/swift/wiki/faq)"))
    #expect(result.contains("[rules](https://www.reddit.com/r/swift/about/rules)"))
    #expect(result.contains("[site](https://swift.org)"))
    #expect(result.contains("[top](#top)"))
  }

  @Test func onlyTheLatestMultisFetchWrites() {
    let account = UUID()
    let older = RedditAPI.beginMultisFetch(for: account)
    let newer = RedditAPI.beginMultisFetch(for: account)
    #expect(!RedditAPI.isLatestMultisFetch(older, for: account))
    #expect(RedditAPI.isLatestMultisFetch(newer, for: account))
    #expect(RedditAPI.isLatestMultisFetch(RedditAPI.beginMultisFetch(for: UUID()), for: account) == false)
  }

  @Test func resolvesTitledAndReferenceWikiLinksButLeavesImagesAlone() {
    let markdown = """
    [FAQ](faq "Questions") and [More][more] and ![gif](giphy|PlaceholderGIF) and ![pic](banner.png)

    [more]: rules
    """
    let result = SubredditWikiTab.absolutizingLinks(in: markdown, subreddit: "swift")
    #expect(result.contains(#"[FAQ](https://www.reddit.com/r/swift/wiki/faq "Questions")"#))
    #expect(result.contains("[more]: https://www.reddit.com/r/swift/wiki/rules"))
    #expect(result.contains("![gif](giphy|PlaceholderGIF)"))
    #expect(result.contains("![pic](banner.png)"))
  }
}
