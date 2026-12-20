import Foundation
import Testing
@testable import HelioKit

@MainActor
struct ReadingToolsTests {
  @Test func historyMatchesTermsAcrossTitleCommunityAndAuthor() {
    let entry = RecentlyReadEntry(postID: "post", subreddit: "example", title: "Café guide", author: "sample", readAt: Date())
    #expect(entry.matches("  CAFÉ  r/example u/sample "))
    #expect(entry.matches("guide sample"))
    #expect(!entry.matches("guide unrelated"))
    #expect(entry.matches("  "))
  }

  @Test func settingsFindControlsAndDistinctPanels() {
    let results = SettingsSearchResult.all
    #expect(Set(results.map(\.id)).count == results.count)
    #expect(SettingsSearchResult.matching("autoplay").first?.panel == .behavior)
    #expect(SettingsSearchResult.matching("default browser").first?.panel == .behavior)
    #expect(SettingsSearchResult.matching("history clear").first?.panel == .general)
    #expect(SettingsSearchResult.matching("swipe").contains { $0.panel == .commentSwipe })
    #expect(SettingsSearchResult.matching("text size").first?.panel == .appearance)
    #expect(SettingsSearchResult.matching("sync credentials", supportsCredentialSync: false).isEmpty)
    #expect(SettingsSearchResult.matching("live text", supportsLiveText: false).isEmpty)
    #expect(SettingsSearchResult.matching("live text", supportsCredentialSync: false).first?.panel == .behavior)
    #expect(SettingsSearchResult.matching("dummy missing key").isEmpty)
  }

  @Test func temporaryKeywordsExpireWithoutChangingPermanentFilters() throws {
    let now = Date()
    var settings = ContentFilterDefSettings(keywords: ["permanent"])
    settings.mutedKeywords = ["finale": now.addingTimeInterval(60)]
    let decoded = try JSONDecoder().decode(ContentFilterDefSettings.self, from: JSONEncoder().encode(settings))
    let post = PostData.fixture(id: "fixture", title: "The FINALE")
    #expect(ContentFilter(decoded, now: now).hides(post))
    let after = ContentFilter(decoded, now: now.addingTimeInterval(60))
    #expect(!after.hides(post))
    #expect(after.hides(PostData.fixture(id: "other", title: "A permanent keyword")))
  }
}
