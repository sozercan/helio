import Foundation
import Synchronization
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

  @Test func runsMultisFetchesForAnAccountOneAtATimeInOrder() async {
    let account = UUID()
    let order = Mutex<[Int]>([])
    async let first = RedditAPI.runMultisFetchSerially(for: account) {
      try? await Task.sleep(for: .milliseconds(100))
      order.withLock { $0.append(1) }
      return false
    }
    try? await Task.sleep(for: .milliseconds(10))
    async let second = RedditAPI.runMultisFetchSerially(for: account) {
      order.withLock { $0.append(2) }
      return true
    }
    let results = await (first, second)
    #expect(results.0 == false)
    #expect(results.1 == true)
    #expect(order.withLock { $0 } == [1, 2])
  }

  @Test func resolvesRelativeWikiLinksAgainstTheWiki() throws {
    let base = try #require(SubredditWikiTab.baseURL(for: "swift"))
    #expect(URL(string: "faq", relativeTo: base)?.absoluteString == "https://www.reddit.com/r/swift/wiki/faq")
    #expect(URL(string: "/r/apple/wiki/index", relativeTo: base)?.absoluteString == "https://www.reddit.com/r/apple/wiki/index")
    #expect(URL(string: "https://swift.org", relativeTo: base)?.absoluteString == "https://swift.org")
  }
}
