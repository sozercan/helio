import Foundation
import Testing
@testable import HelioKit

struct SensitivityTests {
  private func post(_ marks: [Sensitivity] = [], subreddit: String = "outersub", original: PostData? = nil) -> PostData {
    var data = PostData.fixture(id: "abc", subreddit: subreddit)
    data.subreddit_id = nil
    data.link_flair_text = nil
    data.over_18 = marks.contains(.nsfw)
    data.spoiler = marks.contains(.spoiler)
    data.crosspost_parent_list = original.map { [$0] }
    return data
  }

  private func veil(_ data: PostData, settings: SubredditFeedDefSettings = .init(), blurNSFW: Bool = true, blurSpoilers: Bool = true) -> Sensitivity? {
    settings.veil(for: data, blurNSFW: blurNSFW, blurSpoilers: blurSpoilers)
  }

  @Test func eitherMarkHidesTheMedia() {
    #expect(veil(post()) == nil)
    #expect(veil(post([.nsfw])) == .nsfw)
    #expect(veil(post([.spoiler])) == .spoiler)
    #expect(veil(post([.nsfw, .spoiler])) == .nsfw)
    #expect(veil(post([.nsfw, .spoiler]), blurNSFW: false) == .spoiler)
    #expect(veil(post([.nsfw]), blurNSFW: false) == nil)
    #expect(veil(post([.spoiler]), blurSpoilers: false) == nil)
  }

  @Test func aCrosspostIsAsSensitiveAsTheStricterOfItsTwoPosts() {
    #expect(veil(post(original: post())) == nil)
    #expect(veil(post(original: post([.nsfw]))) == .nsfw)
    #expect(veil(post(original: post([.spoiler]))) == .spoiler)
    #expect(veil(post([.nsfw], original: post())) == .nsfw)
    #expect(veil(post([.spoiler], original: post([.nsfw]))) == .nsfw)
  }

  @Test func theOriginalsSubredditCanHideACrosspost() {
    var settings = SubredditFeedDefSettings()
    settings.blurNSFWPerSubreddit[.subreddit("originalsub")] = true
    let crosspost = post(original: post([.nsfw], subreddit: "originalsub"))
    #expect(veil(crosspost, settings: settings, blurNSFW: false) == .nsfw)
    #expect(veil(post([.nsfw]), settings: settings, blurNSFW: false) == nil)
  }

  @Test func titlesAreTaggedWithEveryMark() {
    let data = post([.nsfw], original: post([.spoiler]))
    #expect(getTagsFromTitle(data).map(\.label) == ["NSFW", "Spoiler"])
    #expect(postTitleAccessibilityLabel(data) == "\(data.title), NSFW, Spoiler")
    #expect(getTagsFromTitle(post()).isEmpty)
  }
}
