import Foundation
import HelioCore
import Testing

struct ExpiringCacheTests {
  @Test func storesAndRetrievesValuesBeforeExpiration() {
    let cache = ExpiringCache<String>(countLimit: 10)
    let now = Date(timeIntervalSince1970: 1000)
    let value = "video"

    cache.set(key: "abc", value: value, expiresAt: now.addingTimeInterval(60))

    #expect(cache.get(key: "abc", now: now.addingTimeInterval(30)) == value)
  }

  @Test func evictsExpiredValuesOnRead() {
    let cache = ExpiringCache<String>(countLimit: 10)
    let now = Date(timeIntervalSince1970: 1000)
    let value = "video"

    cache.set(key: "abc", value: value, expiresAt: now.addingTimeInterval(60))

    #expect(cache.get(key: "abc", now: now.addingTimeInterval(60)) == nil)
    #expect(cache.get(key: "abc", now: now) == nil)
  }

  @Test func removeAllClearsCachedValues() {
    let cache = ExpiringCache<String>(countLimit: 10)
    let value = "video"

    cache.set(key: "abc", value: value)
    cache.removeAll()

    #expect(cache.get(key: "abc") == nil)
  }
}
