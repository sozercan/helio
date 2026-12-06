import Foundation
import Testing
@testable import HelioKit

@Suite("Polls, per-subreddit preferences, and inline translation")
struct PollsAndFeedPreferencesTests {
  @Test("PollData decodes options, total votes, millisecond timestamps, and vote fractions")
  func pollDataDecodesAndComputesBreakdown() throws {
    let json = """
    {
      "options": [
        { "id": "opt1", "text": "Swift", "vote_count": 75 },
        { "id": "opt2", "text": "Rust", "vote_count": 25 }
      ],
      "total_vote_count": 100,
      "voting_end_timestamp": 1700000000000,
      "user_selection": "opt1",
      "is_prediction": false
    }
    """
    let poll = try JSONDecoder().decode(PollData.self, from: Data(json.utf8))
    #expect(poll.normalizedOptions.count == 2)
    #expect(poll.totalVotes == 100)
    #expect(poll.endDate == Date(timeIntervalSince1970: 1_700_000_000))
    #expect(poll.isClosed(now: Date(timeIntervalSince1970: 1_700_000_001)))
    #expect(!poll.isClosed(now: Date(timeIntervalSince1970: 1_699_999_999)))
    #expect(poll.showsVoteBreakdown(now: Date(timeIntervalSince1970: 1_699_999_999)))
    #expect(poll.percentage(for: poll.normalizedOptions[0]) == 75)
    #expect(poll.percentage(for: poll.normalizedOptions[1]) == 25)
  }

  @Test("Open poll without user selection or vote counts hides breakdown")
  func openPollHidesBreakdown() throws {
    let json = """
    {
      "options": [
        { "id": "a", "text": "Option A" },
        { "id": "b", "text": "Option B" }
      ],
      "total_vote_count": 42,
      "voting_end_timestamp": 2000000000000
    }
    """
    let poll = try JSONDecoder().decode(PollData.self, from: Data(json.utf8))
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    #expect(!poll.isClosed(now: now))
    #expect(!poll.showsVoteBreakdown(now: now))
    #expect(poll.percentage(for: poll.normalizedOptions[0]) == 0)
  }

  @Test("Per-subreddit NSFW blur override falls back to global default and matches case-insensitively")
  func perSubredditBlurNSFWResolution() throws {
    var settings = SubredditFeedDefSettings()
    settings.blurNSFWPerSubreddit = ["t5_2qh1i": false, "PHOTOGRAPHY": true]

    #expect(settings.effectiveBlurNSFW(for: ["t5_2qh1i", "AskReddit"], globalDefault: true) == false)
    #expect(settings.effectiveBlurNSFW(for: ["Photography"], globalDefault: false) == true)
    #expect(settings.effectiveBlurNSFW(for: ["photography"], globalDefault: false) == true)
    #expect(settings.effectiveBlurNSFW(for: ["swift"], globalDefault: true) == true)
    #expect(settings.effectiveBlurNSFW(for: ["swift"], globalDefault: false) == false)

    settings.setBlurNSFW(true, canonicalKey: "2qh1i", aliases: ["2qh1i", "t5_2qh1i", "AskReddit"])
    #expect(settings.effectiveBlurNSFW(for: ["t5_2qh1i", "2qh1i", "AskReddit"], globalDefault: false) == true)
    #expect(settings.blurNSFWPerSubreddit["t5_2qh1i"] == nil)

    let legacyJSON = #"{"chunkLoadSize": 50}"#
    let decoded = try JSONDecoder().decode(SubredditFeedDefSettings.self, from: Data(legacyJSON.utf8))
    #expect(decoded.chunkLoadSize == 50)
    #expect(decoded.blurNSFWPerSubreddit.isEmpty)
    #expect(decoded.showHiddenPerSubreddit.isEmpty)

    var crosspostSettings = SubredditFeedDefSettings()
    crosspostSettings.blurNSFWPerSubreddit = ["nsfwsub": false, "protectedsub": true]

    var sfwOuter = PostData.fixture(id: "outer1", subreddit: "sfwsub")
    sfwOuter.over_18 = false
    var nsfwOriginal = PostData.fixture(id: "orig1", subreddit: "nsfwsub")
    nsfwOriginal.over_18 = true
    sfwOuter.crosspost_parent_list = [nsfwOriginal]
    #expect(crosspostSettings.effectiveBlurNSFW(for: sfwOuter, globalDefault: true) == false)

    var nsfwOuter = PostData.fixture(id: "outer2", subreddit: "nsfwsub")
    nsfwOuter.over_18 = true
    var sfwOriginal = PostData.fixture(id: "orig2", subreddit: "sfwsub")
    sfwOriginal.over_18 = false
    nsfwOuter.crosspost_parent_list = [sfwOriginal]
    #expect(crosspostSettings.effectiveBlurNSFW(for: nsfwOuter, globalDefault: true) == false)

    var protectedOriginal = PostData.fixture(id: "orig3", subreddit: "protectedsub")
    protectedOriginal.over_18 = true
    nsfwOuter.crosspost_parent_list = [protectedOriginal]
    #expect(crosspostSettings.effectiveBlurNSFW(for: nsfwOuter, globalDefault: false) == true)
  }

  @Test("show=all parameter is restricted to single-subreddit feeds on API-key accounts")
  func showAllParameterGating() {
    #expect(RedditAPI.resolvedShowParameter(subredditPath: "/r/swift/", showAll: true, isWebSession: false) == "all")
    #expect(RedditAPI.resolvedShowParameter(subredditPath: "swift", showAll: true, isWebSession: false) == "all")
    #expect(RedditAPI.resolvedShowParameter(subredditPath: "swift", showAll: false, isWebSession: false) == nil)
    #expect(RedditAPI.resolvedShowParameter(subredditPath: "swift", showAll: true, isWebSession: true) == nil)
    #expect(RedditAPI.resolvedShowParameter(subredditPath: "", showAll: true, isWebSession: false) == nil)
    #expect(RedditAPI.resolvedShowParameter(subredditPath: "home", showAll: true, isWebSession: false) == nil)
    #expect(RedditAPI.resolvedShowParameter(subredditPath: "all", showAll: true, isWebSession: false) == nil)
    #expect(RedditAPI.resolvedShowParameter(subredditPath: "popular", showAll: true, isWebSession: false) == nil)
    #expect(RedditAPI.resolvedShowParameter(subredditPath: "saved", showAll: true, isWebSession: false) == nil)
    #expect(RedditAPI.resolvedShowParameter(subredditPath: savedKeyword, showAll: true, isWebSession: false) == nil)
    #expect(RedditAPI.resolvedShowParameter(subredditPath: "swift+iosprogramming", showAll: true, isWebSession: false) == nil)
  }

  @Test("Inline translation is offered only when detected language differs from preferred language")
  func inlineTranslationLanguageOffer() {
    #expect(OnDeviceTranslation.shouldOfferInlineTranslation(for: "Bonjour tout le monde, comment allez-vous aujourd'hui ?", preferredLanguages: ["en-US"]))
    #expect(!OnDeviceTranslation.shouldOfferInlineTranslation(for: "Hello everyone, how are you doing today?", preferredLanguages: ["en-US"]))
    #expect(!OnDeviceTranslation.shouldOfferInlineTranslation(for: "Hi", preferredLanguages: ["fr-FR"]))
  }
}
