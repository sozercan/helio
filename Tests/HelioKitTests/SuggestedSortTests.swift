import Defaults
import Foundation
import Testing
@testable import HelioKit

@MainActor
@Suite(.serialized)
struct SuggestedSortTests {
  private func post(_ id: String = "abc", suggested: String?) -> Post {
    var data = PostData.fixture(id: id)
    data.suggested_sort = suggested
    return Post(data: data, fetchAvatar: false)
  }

  private func withSettings(_ comments: CommentsSectionDefSettings, page: PostPageDefSettings = .init(), _ body: () -> Void) {
    let (savedComments, savedPage) = (Defaults[.CommentsSectionDefSettings], Defaults[.PostPageDefSettings])
    Defaults[.CommentsSectionDefSettings] = comments
    Defaults[.PostPageDefSettings] = page
    body()
    Defaults[.CommentsSectionDefSettings] = savedComments
    Defaults[.PostPageDefSettings] = savedPage
  }

  @Test(arguments: [("qa", CommentSortOption.qa), ("NEW", .new), ("live", .live), ("blank", nil), (nil, nil)] as [(String?, CommentSortOption?)])
  func readsRedditsSuggestion(value: String?, sort: CommentSortOption?) {
    #expect(post(suggested: value).data?.suggestedSort == sort)
  }

  @Test func aPostOpensInItsSuggestedSort() {
    withSettings(.init(preferredSort: .top)) {
      #expect(PostView.initialSort(for: post(suggested: "qa")) == .qa)
      #expect(PostView.initialSort(for: post(suggested: nil)) == .top)
      #expect(!PostView.awaitsSuggestedSort(for: post(suggested: nil)))
      #expect(PostView.awaitsSuggestedSort(for: Post(id: "abc", subreddit: "apple")))
    }
  }

  @Test func theSettingTurnsSuggestionsOff() {
    withSettings(.init(preferredSort: .top, usesSuggestedSort: false)) {
      #expect(PostView.initialSort(for: post(suggested: "qa")) == .top)
      #expect(!PostView.awaitsSuggestedSort(for: Post(id: "abc", subreddit: "apple")))
    }
  }

  @Test func aSortSavedForThePostWins() {
    var page = PostPageDefSettings()
    page.perPostSort = true
    page.postSorts = ["abc": .old]
    withSettings(.init(preferredSort: .top), page: page) {
      #expect(PostView.initialSort(for: post(suggested: "qa")) == .old)
      #expect(!PostView.awaitsSuggestedSort(for: Post(id: "abc", subreddit: "apple")))
      #expect(PostView.initialSort(for: post("other", suggested: "qa")) == .qa)
    }
  }

  @Test func settingsSavedBeforeTheSettingUseSuggestions() throws {
    let decoded = try JSONDecoder().decode(CommentsSectionDefSettings.self, from: Data("{}".utf8))
    #expect(decoded.usesSuggestedSort)
  }

  private func load(_ session: PostSession, _ data: PostData?, commentID: ThingID? = nil, isCurrent: () -> Bool = { true }, results: [Result<CommentThread, RequestFailure>] = []) async -> (sorts: [CommentSortOption], result: Result<CommentThread, RequestFailure>) {
    var sorts: [CommentSortOption] = []
    let result = await session.loadThread(commentID: commentID, data: { sorts.isEmpty ? nil : data }, isCurrent: isCurrent, fetch: { sort, again in
      #expect(again == !sorts.isEmpty)
      sorts.append(sort)
      return results.indices.contains(sorts.count - 1) ? results[sorts.count - 1] : .success(CommentThread())
    })
    return (sorts, result)
  }

  @Test func aPostOpenedFromALinkLoadsAgainInItsSuggestedSort() async {
    let session = PostSession(account: nil, sort: .confidence, awaitsSuggestedSort: true)
    let data = post(suggested: "new").data
    #expect(await load(session, data).sorts == [.confidence, .new])
    #expect(session.sort == .new)
    #expect(await load(session, data).sorts == [.new])
  }

  @Test func noSecondRequestWithoutADifferentSuggestion() async {
    for suggested in [nil, "confidence"] {
      let session = PostSession(account: nil, sort: .confidence, awaitsSuggestedSort: true)
      #expect(await load(session, post(suggested: suggested).data).sorts == [.confidence])
    }
    let session = PostSession(account: nil, sort: .top)
    #expect(await load(session, post(suggested: "new").data).sorts == [.top])
  }

  @Test func aFailedSecondRequestKeepsTheFirstComments() async {
    let session = PostSession(account: nil, sort: .confidence, awaitsSuggestedSort: true)
    let thread = CommentThread()
    let loaded = await load(session, post(suggested: "new").data, results: [.success(thread), .failure(.refused)])
    #expect((try? loaded.result.get()) === thread)
    #expect(session.sort == .confidence)
  }

  @Test func aLinkedCommentKeepsItsSortUntilTheFullConversationLoads() async {
    let session = PostSession(account: nil, sort: .confidence, awaitsSuggestedSort: true)
    let data = post(suggested: "new").data
    #expect(await load(session, data, commentID: ThingID(.comment, "c1")).sorts == [.confidence])
    var sorts: [CommentSortOption] = []
    _ = await session.loadThread(commentID: nil, data: { data }, isCurrent: { true }, fetch: { sort, _ in
      sorts.append(sort)
      return .success(CommentThread())
    })
    #expect(sorts == [.new])
  }

  @Test func aSortTheReaderPicksStays() async {
    let session = PostSession(account: nil, sort: .confidence, awaitsSuggestedSort: true)
    session.selectSort(.old, for: "abc")
    #expect(await load(session, post(suggested: "new").data).sorts == [.old])
    #expect(session.sort == .old)
  }

  @Test func aReplacedLoadDoesntAskAgain() async {
    let session = PostSession(account: nil, sort: .confidence, awaitsSuggestedSort: true)
    #expect(await load(session, post(suggested: "new").data, isCurrent: { false }).sorts == [.confidence])
    #expect(session.sort == .confidence)
  }
}
