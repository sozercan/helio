import Foundation
import Testing
@testable import HelioKit

@Suite("Session restoration, recently read history, and diagnostic redaction")
struct SessionHistoryAndDiagnosticsTests {
  @Test("ReadingSessionStore persists open post and scroll anchor and decodes legacy snapshots")
  func readingSessionStoreRoundTripAndLegacyDecoding() throws {
    let suiteName = "helio.tests.reading-session.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let accountID = UUID()
    let postRef = ReadingSessionPostRef(postID: "abc123", subreddit: "swift")
    ReadingSessionStore.save(
      feedName: "swift",
      accountID: accountID,
      openPost: postRef,
      scrollAnchorID: "post-42",
      defaults: defaults,
      now: Date(timeIntervalSince1970: 1_700_000_000),
    )

    let loaded = try #require(ReadingSessionStore.load(accountID: accountID, defaults: defaults))
    #expect(loaded.feedName == "swift")
    #expect(loaded.openPost == postRef)
    #expect(loaded.scrollAnchorID == "post-42")

    ReadingSessionStore.updateScrollAnchor("post-99", forFeed: "swift", accountID: accountID, defaults: defaults)
    let updated = try #require(ReadingSessionStore.load(accountID: accountID, defaults: defaults))
    #expect(updated.scrollAnchorID == "post-99")
    #expect(updated.openPost == postRef)

    let legacyJSON = """
    {
      "\(accountID.uuidString)": {
        "accountID": "\(accountID.uuidString)",
        "feedName": "iosprogramming",
        "savedAt": 1700000000
      }
    }
    """
    let decoded = try JSONDecoder().decode([String: ReadingSessionSnapshot].self, from: Data(legacyJSON.utf8))
    let legacy = try #require(decoded[accountID.uuidString])
    #expect(legacy.feedName == "iosprogramming")
    #expect(legacy.openPost == nil)
    #expect(legacy.scrollAnchorID == nil)

    let path: [Router.NavDest] = [
      .reddit(.subFeed(Subreddit(name: "swift"))),
      .reddit(.post(Post(id: "oldpost", subreddit: "swift"))),
      .reddit(.subFeed(Subreddit(name: "apple"))),
    ]
    #expect(ReadingSessionStore.latestFeedName(in: path) == "apple")
    #expect(ReadingSessionStore.latestPostReference(in: path) == nil)
  }

  @Test("RecentlyReadStore isolates accounts, deduplicates in recency order, and enforces cap")
  func recentlyReadStoreIsolationAndOrdering() async {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("helio-recent-\(UUID().uuidString)", isDirectory: true)
    let fileURL = tempDir.appendingPathComponent("recentlyRead.json")
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let store = RecentlyReadStore(fileURL: fileURL)
    let accountA = UUID()
    let accountB = UUID()

    let genBeforeClear = store.currentClearGeneration(for: accountA)
    store.record(postID: "p1", subreddit: "swift", title: "First", author: "alice", accountID: accountA, now: Date(timeIntervalSince1970: 100))
    store.record(postID: "p2", subreddit: "swift", title: "Second", author: "bob", accountID: accountA, now: Date(timeIntervalSince1970: 200))
    store.record(postID: "p1", subreddit: "swift", title: "First Revisited", author: "alice", accountID: accountA, now: Date(timeIntervalSince1970: 300))
    store.record(postID: "p0", subreddit: "swift", title: "Older Deferred", author: "dan", accountID: accountA, now: Date(timeIntervalSince1970: 150))
    store.record(postID: "p9", subreddit: "rust", title: "Other Account", author: "carol", accountID: accountB, now: Date(timeIntervalSince1970: 400))

    let entriesA = store.entries(for: accountA)
    #expect(entriesA.map(\.postID) == ["p1", "p2", "p0"])
    #expect(entriesA.first?.title == "First Revisited")

    let entriesB = store.entries(for: accountB)
    #expect(entriesB.map(\.postID) == ["p9"])

    await store.flushPersistenceForTesting()
    let reloaded = RecentlyReadStore(fileURL: fileURL)
    #expect(reloaded.entries(for: accountA).map(\.postID) == ["p1", "p2", "p0"])
    #expect(reloaded.entries(for: accountB).map(\.postID) == ["p9"])

    store.clear(accountID: accountA)
    store.record(
      postID: "stale",
      subreddit: "swift",
      title: "Stale Deferred",
      author: "alice",
      accountID: accountA,
      now: Date(timeIntervalSince1970: 120),
      expectedClearGeneration: genBeforeClear,
    )
    #expect(store.entries(for: accountA).isEmpty)
    #expect(store.entries(for: accountB).map(\.postID) == ["p9"])

    let genAfterClear = store.currentClearGeneration(for: accountA)
    store.record(postID: "p3", subreddit: "swift", title: "Third", author: "eve", accountID: accountA, now: Date(timeIntervalSince1970: 500))
    store.remove(
      postID: "p3",
      accountID: accountA,
      now: Date(timeIntervalSince1970: 550),
      expectedClearGeneration: genAfterClear,
      onlyIfNotNewerThan: Date(timeIntervalSince1970: 520),
    )
    #expect(store.entries(for: accountA).isEmpty)

    store.record(
      postID: "p3",
      subreddit: "swift",
      title: "Stale Pending Visit",
      author: "eve",
      accountID: accountA,
      now: Date(timeIntervalSince1970: 510),
      expectedClearGeneration: genAfterClear,
    )
    #expect(store.entries(for: accountA).isEmpty)

    store.record(
      postID: "p3",
      subreddit: "swift",
      title: "Reopened Visit",
      author: "eve",
      accountID: accountA,
      now: Date(timeIntervalSince1970: 530),
      expectedClearGeneration: genAfterClear,
    )
    #expect(store.entries(for: accountA).map(\.title) == ["Reopened Visit"])

    let totalVisits = RecentlyReadStore.maxEntriesPerAccount + 10
    for index in 0 ..< totalVisits {
      store.record(
        postID: "cap-\(index)",
        subreddit: "swift",
        title: "Post \(index)",
        author: "alice",
        accountID: accountA,
        now: Date(timeIntervalSince1970: Double(1000 + index)),
      )
    }
    await store.flushPersistenceForTesting()
    let capReloaded = RecentlyReadStore(fileURL: fileURL)
    let cappedEntries = capReloaded.entries(for: accountA)
    #expect(cappedEntries.count == RecentlyReadStore.maxEntriesPerAccount)
    #expect(cappedEntries.first?.postID == "cap-\(totalVisits - 1)")
    #expect(cappedEntries.last?.postID == "cap-10")
    #expect(!cappedEntries.contains { $0.postID == "cap-0" || $0.postID == "p3" })
    #expect(capReloaded.entries(for: accountB).map(\.postID) == ["p9"])
  }

  @Test("DiagnosticLogRedactor scrubs tokens, cookies, emails, paths, and usernames")
  func diagnosticLogRedactorScrubsSensitiveData() {
    let raw = """
    Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.payload.sig
    URL: https://oauth.reddit.com/api/v1/me?access_token=secret123&foo=bar&token_v2=xyz999
    Cookie: reddit_session=abc; token_v2=def
    Contact: user.name+tag@example.com
    Path: /Users/testuser/Library/Application Support/Helio/data.json
    Container: /var/mobile/Containers/Data/Application/12345678-1234-1234-1234-1234567890AB/Documents
    Profile: u/sample_user and /user/another_user
    """
    let redacted = DiagnosticLogRedactor.redact(raw)

    #expect(!redacted.contains("eyJhbGciOiJIUzI1NiJ9"))
    #expect(!redacted.contains("secret123"))
    #expect(!redacted.contains("xyz999"))
    #expect(!redacted.contains("reddit_session=abc"))
    #expect(!redacted.contains("user.name+tag@example.com"))
    #expect(!redacted.contains("/Users/testuser"))
    #expect(!redacted.contains("12345678-1234-1234-1234-1234567890AB"))
    #expect(!redacted.contains("sample_user"))
    #expect(!redacted.contains("another_user"))
    #expect(redacted.contains("foo=bar"))
    #expect(redacted.contains("[REDACTED]"))
    #expect(redacted.contains("[REDACTED_EMAIL]"))
    #expect(redacted.contains("[REDACTED_PATH]"))
    #expect(redacted.contains("[REDACTED_USER]"))
  }
}
