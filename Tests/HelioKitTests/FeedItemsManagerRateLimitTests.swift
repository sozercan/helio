import Defaults
import Foundation
import Testing
@testable import HelioKit

@MainActor
extension FeedItemsManagerTests {
  @Test func aFallbackHostLimitRetriesAFailedPageButDoesNotHoldTheNextFetch() async {
    await withHideOnRead(false) {
      let resetAt = Date().addingTimeInterval(60)
      var hostsChecked: [String] = []
      var attempts = 0
      var sleepContinuation: CheckedContinuation<Void, Never>?
      let manager = FeedItemsManager(
        sorting: nil,
        hideReadPosts: false,
        currentCredential: { Self.testCredential },
        rateLimitedUntil: { _, host in
          hostsChecked.append(host)
          return nil
        },
        sleepUntil: { _ in
          await withCheckedContinuation { continuation in
            sleepContinuation = continuation
          }
        },
        fetchFn: { _, _, _, _, _ in
          attempts += 1
          if attempts == 1 {
            return .failure(.rateLimited(until: resetAt))
          }
          return .page([post("recovered", read: false)], nil)
        },
      )

      await manager.reload()
      #expect(attempts == 1)
      #expect(manager.displayMode == .error(.reload, .rateLimited(until: resetAt)))
      #expect(hostsChecked == [RedditRateLimit.apiHost])

      for _ in 0 ..< 50 where sleepContinuation == nil {
        try? await Task.sleep(for: .milliseconds(10))
      }
      sleepContinuation?.resume()
      for _ in 0 ..< 50 where manager.displayMode.isError || attempts < 2 {
        try? await Task.sleep(for: .milliseconds(10))
      }

      #expect(attempts == 2)
      #expect(ids(manager.entities) == ["recovered"])
    }
  }

  @Test func eachFailureReplacesTheReasonBeforeIt() async throws {
    let warning = try #require(GatedSubredditWarning(answer: Data(#"{"reason":"gated"}"#.utf8), requestURL: "https://oauth.reddit.com/r/example/hot.json"))
    let failures: [RequestFailure] = [.gated(warning), .status(503)]
    var attempts = 0
    let manager = FeedItemsManager(sorting: nil, currentCredential: { Self.testCredential }, rateLimitedUntil: { _, _ in nil }, fetchFn: { _, _, _, _, _ in
      attempts += 1
      return .failure(failures[attempts - 1])
    })
    await manager.reload()
    #expect(manager.displayMode == .error(.reload, .gated(warning)))
    await manager.retry()
    #expect(manager.displayMode == .error(.reload, .status(503)))
  }
}
