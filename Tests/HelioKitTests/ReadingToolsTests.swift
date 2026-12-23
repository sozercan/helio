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
    #expect(SettingsSearchResult.matching("autoplay").first?.panel == .media)
    #expect(SettingsSearchResult.matching("default browser").first?.panel == .general)
    #expect(SettingsSearchResult.matching("history clear").first?.panel == .storage)
    #expect(SettingsSearchResult.matching("swipe").contains { $0.panel == .commentSwipe })
    #expect(SettingsSearchResult.matching("text size").first?.panel == .appearance)
    #expect(SettingsSearchResult.matching("sync credentials", supportsCredentialSync: false).isEmpty)
    #expect(SettingsSearchResult.matching("live text", supportsLiveText: false).isEmpty)
    #expect(SettingsSearchResult.matching("live text", supportsCredentialSync: false).first?.panel == .media)
    #expect(SettingsSearchResult.matching("dummy missing key").isEmpty)
  }

  @Test func settingsKeepOldSearchTermsAndRespectCapabilities() throws {
    let categories = SettingsSearchResult.categories
    #expect(Set(categories.map(\.panel)).count == categories.count)
    #expect(SettingsSearchResult.all.allSatisfy { $0.category != nil })
    #expect(SettingsSearchResult.matching("comment skipper").first?.id == "Jump button")
    #expect(SettingsSearchResult.matching("jump button mode").first?.id == "Jump button")
    #expect(SettingsSearchResult.matching("Loading limit").first?.panel == .feeds)
    #expect(SettingsSearchResult.matching("Save sort per subreddit").first?.panel == .feeds)
    #expect(SettingsSearchResult.matching("Navigation everywhere").first?.panel == .gestures)
    #expect(SettingsSearchResult.matching("Credentials").first?.panel == .credentials)
    #expect(SettingsSearchResult.matching("Lock Helio", supportsAppLock: false).isEmpty)
    #expect(SettingsSearchResult.matching("dark background", showsDarkBackground: false).isEmpty)
    let swipe = try #require(SettingsSearchResult.matching("Posts swipe settings").first)
    #expect(swipe.path(swipeAnywhere: false) == [.setting(.gestures), .setting(.postSwipe)])
    #expect(swipe.path(swipeAnywhere: true) == [.setting(.gestures)])
    let gallery = try #require(SettingsSearchResult.matching("More Themes").first)
    #expect(gallery.path(swipeAnywhere: false) == [.setting(.appearance), .setting(.themeGallery)])
  }

  @Test func onlyApplicableThemesShowDarkBackground() {
    var settings = AppearanceDefSettings()
    #expect(settings.showsDarkBackground(themeID: .preset("default")))
    #expect(!settings.showsDarkBackground(themeID: .preset("sepia")))
    #expect(!settings.showsDarkBackground(themeID: .imported(UUID())))
    settings.colorScheme = .dark
    #expect(settings.showsDarkBackground(themeID: .preset("mint")))
    settings.colorScheme = .light
    #expect(!settings.showsDarkBackground(themeID: .preset("default")))
  }

  @Test func jumpButtonUsesExistingModeAndRetainsItWhenTurnedOff() throws {
    var settings = CommentsSectionDefSettings(commentSkipperMode: .newComments)
    #expect(settings.jumpButton == .newComments)
    settings.jumpButton = nil
    #expect(!settings.commentSkipper)
    let saved = try JSONDecoder().decode(CommentsSectionDefSettings.self, from: JSONEncoder().encode(settings))
    #expect(saved.jumpButton == nil)
    #expect(saved.commentSkipperMode == .newComments)
    settings.jumpButton = .originalPoster
    #expect(settings.commentSkipper)
    #expect(settings.commentSkipperMode == .originalPoster)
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
