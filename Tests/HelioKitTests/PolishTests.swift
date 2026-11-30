import Alamofire
import Foundation
import Synchronization
import Testing
@testable import HelioKit

struct PolishTests {
  @Test func buildsMultiPathsAndNames() {
    #expect(RedditAPI.multiPath(owner: "someone", name: "tech") == "/user/someone/m/tech")
    #expect(RedditAPI.multiEndpoint("/user/someone/m/tech") == "/api/multi/user/someone/m/tech")
    #expect(RedditAPI.multiEndpoint("/user/someone/m/tech/", subreddit: "swift") == "/api/multi/user/someone/m/tech/r/swift")
    #expect(RedditAPI.multiEndpoint("/user/someone/m/tech", subreddit: "swift") == "/api/multi/user/someone/m/tech/r/swift")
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
    #expect(RedditAPI.wikiResult(content: nil, statusCode: nil) == .failed)
  }

  @Test func countsAMultiAsCreatedOnlyWhenThisRequestMadeIt() {
    #expect(RedditAPI.createMultiOutcome(posted: true, existedBefore: false, existsAfter: nil) == .created)
    #expect(RedditAPI.createMultiOutcome(posted: false, existedBefore: true, existsAfter: true) == .alreadyExists)
    #expect(RedditAPI.createMultiOutcome(posted: false, existedBefore: false, existsAfter: true) == .created)
    #expect(RedditAPI.createMultiOutcome(posted: false, existedBefore: false, existsAfter: false) == .failed)
    #expect(RedditAPI.createMultiOutcome(posted: false, existedBefore: nil, existsAfter: true) == .failed)
  }

  @Test func comparesMultiPathsIgnoringCaseAndTrailingSlashes() {
    #expect(RedditAPI.normalizedMultiPath("/user/Someone/m/Tech/") == "/user/someone/m/tech")
    #expect(RedditAPI.normalizedMultiPath("/user/someone/m/tech") == "/user/someone/m/tech")
  }

  @Test func countsAnEmptyReplyToAMultiChangeAsSuccess() {
    #expect(RedditAPI.multiRequestSucceeded(.success("{}")))
    #expect(RedditAPI.multiRequestSucceeded(.failure(.responseSerializationFailed(reason: .inputDataNilOrZeroLength))))
    #expect(!RedditAPI.multiRequestSucceeded(.failure(.responseValidationFailed(reason: .unacceptableStatusCode(code: 403)))))
  }

  @Test func letsYouEditOnlyYourOwnMultis() {
    #expect(RedditAPI.canEditMulti(path: "/user/Someone/m/tech", userName: "someone"))
    #expect(!RedditAPI.canEditMulti(path: "/user/other/m/tech", userName: "someone"))
    #expect(!RedditAPI.canEditMulti(path: "/user/someone/m/tech", userName: nil))
  }

  @Test func runsMultisFetchesForAnAccountOneAtATimeInOrder() async {
    let account = UUID()
    let order = Mutex<[Int]>([])
    let (started, startedSignal) = AsyncStream<Void>.makeStream()
    let (gate, gateSignal) = AsyncStream<Void>.makeStream()
    let first = Task {
      await RedditAPI.runMultisFetchSerially(for: account) {
        startedSignal.yield()
        for await _ in gate {
          break
        }
        order.withLock { $0.append(1) }
        return false
      }
    }
    for await _ in started {
      break
    }
    let (queued, queuedSignal) = AsyncStream<Void>.makeStream()
    let second = Task {
      queuedSignal.yield()
      return await RedditAPI.runMultisFetchSerially(for: account) {
        order.withLock { $0.append(2) }
        return true
      }
    }
    for await _ in queued {
      break
    }
    for _ in 0 ..< 1000 {
      await Task.yield()
    }
    #expect(order.withLock { $0 }.isEmpty)
    gateSignal.yield()
    let results = await (first.value, second.value)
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
