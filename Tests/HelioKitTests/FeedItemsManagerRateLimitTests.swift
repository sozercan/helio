import Defaults
import Foundation
import Testing
@testable import HelioKit

@MainActor
extension FeedItemsManagerTests {
  @Test func aFallbackHostLimitRetriesAFailedPageButDoesNotHoldTheNextFetch() async {
    await withHideOnRead(false) {
      var fallbackLimitedUntil: Date?
      var hostsChecked: [String?] = []
      var attempts = 0
      var sleepContinuation: CheckedContinuation<Void, Never>?
      let manager = FeedItemsManager<SubListingSortOption>(
        sorting: nil,
        hideReadPosts: false,
        currentCredential: { Self.testCredential },
        rateLimitedUntil: { _, host in
          hostsChecked.append(host)
          return host == nil ? fallbackLimitedUntil : nil
        },
        sleepUntil: { _ in
          await withCheckedContinuation { continuation in
            sleepContinuation = continuation
          }
        },
        fetchFn: { _, _, _, _, _ in
          attempts += 1
          if attempts == 1 {
            fallbackLimitedUntil = Date().addingTimeInterval(60)
            return nil
          }
          return ([post("recovered", read: false)], nil)
        },
      )

      await manager.reload()
      #expect(attempts == 1)
      #expect(manager.displayMode == .error)
      #expect(hostsChecked == [RedditRateLimit.apiHost, nil])

      fallbackLimitedUntil = nil
      for _ in 0 ..< 50 where sleepContinuation == nil {
        try? await Task.sleep(for: .milliseconds(10))
      }
      sleepContinuation?.resume()
      for _ in 0 ..< 50 where manager.displayMode == .error || attempts < 2 {
        try? await Task.sleep(for: .milliseconds(10))
      }

      #expect(attempts == 2)
      #expect(ids(manager.entities) == ["recovered"])
    }
  }
}
