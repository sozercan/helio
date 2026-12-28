import Foundation
import Testing
@testable import HelioKit

@MainActor
struct ContentFilterTests {
  private func post(title: String = "A normal title", author: String = "someone", domain: String = "self.swift", flair: String? = nil, nsfw: Bool = false, spoiler: Bool = false) -> PostData {
    var data = PostData.fixture(id: "p", title: title, author: author, domain: domain)
    data.link_flair_text = flair
    data.over_18 = nsfw
    data.spoiler = spoiler
    return data
  }

  @Test func matchesKeywordsAsWholeWordsIgnoringCase() {
    let filter = ContentFilter(ContentFilterDefSettings(keywords: ["apple", "c++"]))
    #expect(filter.hides(post(title: "New APPLE event")))
    #expect(!filter.hides(post(title: "Pineapple pizza")))
    #expect(filter.hides(post(title: "Learning C++ today")))
    #expect(filter.hides(post(title: "C++")))
    #expect(!filter.hides(post(title: "C++Builder release notes")))
    #expect(filter.hides(post(title: "Café apple, crème")))
  }

  @Test func overlappingKeywordsShareUnicodeWordBoundaries() {
    let filter = ContentFilter(ContentFilterDefSettings(keywords: ["car", "cart", "café"]))
    #expect(filter.hides(post(title: "🛒 CART!")))
    #expect(filter.hides(post(title: "CAFÉ")))
    #expect(!filter.hides(post(title: "猫car cart_ café٣")))
  }

  @Test func keywordsStayLiteralAndIgnoreBlankEntries() {
    let filter = ContentFilter(ContentFilterDefSettings(keywords: [" ", " a|b ", "[tag]", #"\d+"#]))
    #expect(filter.hides(post(title: "a|b")))
    #expect(filter.hides(post(title: "[tag]")))
    #expect(filter.hides(post(title: #"Try \d+"#)))
    #expect(!filter.hides(post(title: "a b t 123")))
    #expect(ContentFilter(ContentFilterDefSettings(keywords: ["", " \n"])).isEmpty)
  }

  @Test func largeKeywordListsIncludeTheLastPartialBatchAndActiveMutes() {
    let now = Date()
    var settings = ContentFilterDefSettings(keywords: (0 ..< 1000).map { "term\($0)" })
    settings.mutedKeywords = ["finale": now.addingTimeInterval(60)]
    let filter = ContentFilter(settings, now: now)
    #expect(filter.hides(post(title: "term999")))
    #expect(filter.hides(post(title: "finale")))
    #expect(!filter.hides(post(title: "term1000")))

    settings.keywords = ["replacement"]
    let updated = ContentFilter(settings, now: now.addingTimeInterval(60))
    #expect(!updated.hides(post(title: "term999 finale")))
    #expect(updated.hides(post(title: "replacement")))
  }

  @Test func matchesUsersFlairsAndDomains() {
    let filter = ContentFilter(ContentFilterDefSettings(users: ["u/Spammer"], domains: ["https://www.Example.com/path"], flairs: [" Meme "]))
    #expect(filter.hides(post(author: "spammer")))
    #expect(filter.hides(post(domain: "example.com")))
    #expect(filter.hides(post(domain: "i.example.com")))
    #expect(!filter.hides(post(domain: "notexample.com")))
    #expect(filter.hides(post(flair: "meme")))
    #expect(!filter.hides(post(flair: "Discussion")))
  }

  @Test func hidesNSFWAndSpoilersOnlyWhenAsked() {
    #expect(!ContentFilter(ContentFilterDefSettings()).hides(post(nsfw: true, spoiler: true)))
    #expect(ContentFilter(ContentFilterDefSettings(hideNSFW: true)).hides(post(nsfw: true)))
    #expect(ContentFilter(ContentFilterDefSettings(hideSpoilers: true)).hides(post(spoiler: true)))
  }

  @Test func hidesCrosspostsOfNSFWOrSpoilerPosts() {
    var crosspost = post()
    crosspost.crosspost_parent_list = [post(nsfw: true, spoiler: true)]
    #expect(ContentFilter(ContentFilterDefSettings(hideNSFW: true)).hides(crosspost))
    #expect(ContentFilter(ContentFilterDefSettings(hideSpoilers: true)).hides(crosspost))
    #expect(!ContentFilter(ContentFilterDefSettings()).hides(crosspost))
  }

  @Test func decodesSettingsWithMissingFields() throws {
    let settings = try JSONDecoder().decode(ContentFilterDefSettings.self, from: Data(#"{"keywords":["x"]}"#.utf8))
    #expect(settings.keywords == ["x"])
    #expect(!settings.hideNSFW)
    #expect(settings.users.isEmpty)
  }

  @Test func feedsDropFilteredContent() async {
    let credential = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant")
    func entity(_ id: String, _ title: String) -> RedditEntityType {
      let item = Post(id: id)
      item.data = PostData.fixture(id: id, title: title)
      return .post(item)
    }
    let manager = FeedItemsManager(
      sorting: nil,
      hideFilteredContent: true,
      contentFilter: { ContentFilter(ContentFilterDefSettings(keywords: ["election"])) },
      currentCredential: { credential },
      fetchFn: { _, _, _, _, _ in .page([entity("a", "Election results"), entity("b", "Cute cat")], nil) },
    )
    await manager.reload()
    #expect(manager.entities.count == 1)
    if case let .post(post) = manager.entities.first {
      #expect(post.data?.id == "b")
    }
  }
}
