import Defaults
import Foundation
import Observation
import Synchronization
import Testing
@testable import HelioKit

@MainActor
struct CommentTreeTests {
  @Observable
  final class Selection {
    var authorization: RedditCredential.AuthorizationID?
  }

  @Test func resolvesBlockedAuthorsOncePerTreeAndObservesAccountChanges() throws {
    let account = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant")
    let authorization = try #require(account.authorizationID)
    let selection = Selection()
    selection.authorization = authorization
    var reads = 0
    let hidden = HiddenContent(currentAuthorization: {
      reads += 1
      return selection.authorization
    }, blockedAuthors: [:], saveBlockedAuthors: { _ in })
    let thread = CommentThread([
      .comment("root", replies: [.comment("nested", author: "Blocked", replies: [.comment("leaf")])]),
      .comment("other", collapsed: true, replies: [.comment("hidden")]),
    ])
    func ids() -> [String] {
      CommentTree.rows(for: thread, hidden: hidden).compactMap { $0.comment?.identity.bareID }
    }

    #expect(ids() == ["root", "nested", "leaf", "other"])
    #expect(reads == 0)
    hidden.blocked("BLOCKED", for: authorization)
    let changed = Mutex(false)
    let blocked = withObservationTracking {
      ids()
    } onChange: {
      changed.withLock { $0 = true }
    }
    #expect(blocked == ["root", "nested", "other"])
    #expect(reads == 1)
    selection.authorization = nil
    #expect(changed.withLock { $0 })
    #expect(ids() == ["root", "nested", "leaf", "other"])
    #expect(reads == 2)
    selection.authorization = authorization
    thread.comment("nested").helioData?.userCollapse = false
    #expect(ids() == ["root", "nested", "leaf", "other"])
  }

  @Test func bulkCollapseKeepsNestedPreferencesAndLeavesAloneLeafComments() {
    let thread = CommentThread([.comment("root", replies: [.comment("nested", collapsed: true)]), .comment("leaf")])
    CommentJumpNavigator.setThreadsCollapsed(true, in: thread)
    #expect(CommentJumpNavigator.orderedCommentIDs(in: thread) == ["roott1", "leaft1"])
    #expect(!thread.comment("leaf").isCollapsed)
    CommentJumpNavigator.setThreadsCollapsed(false, in: thread)
    #expect(CommentJumpNavigator.orderedCommentIDs(in: thread) == ["roott1", "nestedt1", "leaft1"])
    #expect(thread.comment("nested").isCollapsed)
  }

  @Test func originalPosterNavigationUsesVisibleRepliesInOrder() {
    let thread = CommentThread([.comment("root", replies: [.comment("nested")]), .comment("next")])
    thread.comment("nested").data?.is_submitter = true
    thread.comment("next").data?.is_submitter = true
    func targets() -> [String] {
      CommentJumpNavigator.targetIDs(in: thread, mode: .originalPoster, seenCommentIDs: nil, activeUsername: nil)
    }
    #expect(targets() == ["nestedt1", "nextt1"])
    thread.comment("root").helioData?.userCollapse = true
    #expect(targets() == ["nextt1"])
  }

  @Test func seenBadgesAndNewCommentJumpsUseExactBareIDsFromTheSnapshot() {
    let session = PostSession(account: nil, sort: .confidence)
    let thread = CommentThread([.comment("abc", replies: [.comment("ab")]), .comment("def")])
    let rows = CommentTree.rows(for: thread)
    func badges() -> [String] {
      rows.filter { $0.isUnseen(in: session.seenCommentIDs) }.map(\.id)
    }
    func targets() -> [String] {
      CommentJumpNavigator.targetIDs(in: thread, mode: .newComments, seenCommentIDs: session.seenCommentIDs, activeUsername: nil)
    }

    session.snapshotSeenComments(nil)
    #expect(badges().isEmpty)
    #expect(targets().isEmpty)
    session.snapshotSeenComments("")
    #expect(badges() == ["abct1", "abt1", "deft1"])
    #expect(targets() == badges())
    session.snapshotSeenComments("abc, , abc, def\n")
    #expect(badges() == ["abt1"])
    #expect(targets() == badges())
  }

  @Test func flattensDepthFirstBetweenRootDecorations() {
    let rows = CommentTree.rows(for: CommentThread([
      .comment("a", replies: [.comment("a1", replies: [.comment("a1x")]), .comment("a2")]),
      .comment("b"),
    ]))
    #expect(rows.map(\.id) == ["at1-top", "at1", "a1t1", "a1xt1", "a2t1", "at1-bottom", "bt1-top", "bt1", "bt1-bottom"])
    #expect(rows[5].kind == .rootBottom(isLastRoot: false))
    #expect(rows[8].kind == .rootBottom(isLastRoot: true))
    #expect(rows[1].isRoot)
    #expect(!rows[2].isRoot)
  }

  @Test func buildsThreadArrowsPerLevel() {
    let thread = CommentThread([.comment("a", replies: [.comment("a1", replies: [.comment("a1x")]), .comment("a2", replies: [.comment("a2x")])])])
    let arrows = Dictionary(uniqueKeysWithValues: CommentTree.rows(for: thread).compactMap { row in row.comment.map { ($0.identity.bareID, row.arrowKinds) } })
    #expect(arrows["a"] == [])
    #expect(arrows["a1"] == [.straightCurve])
    #expect(arrows["a1x"] == [.straight, .curve])
    #expect(arrows["a2"] == [.curve])
    #expect(arrows["a2x"] == [.empty, .curve])
  }

  @Test func collapsedCommentHidesRepliesAndCountsThem() {
    let thread = CommentThread([.comment("a", collapsed: true, replies: [
      .comment("a1", replies: [.comment("a1x")]),
      .more("more1", under: ThingID(.comment, "a"), count: 5),
    ])])
    let rows = CommentTree.rows(for: thread)
    #expect(rows.map(\.id) == ["at1-top", "at1", "at1-bottom"])
    #expect(rows[1].kind == .comment(thread.comment("a"), hiddenReplyCount: 7, hasReplies: true))
  }

  @Test func routesMoreStubsAndKeysContinueThreadsByParent() {
    let a1 = ThingID(.comment, "a1"), a2 = ThingID(.comment, "a2")
    let thread = CommentThread([.comment("a", replies: [
      .comment("a1", replies: [.more("_", under: a1, depth: 2)]),
      .comment("a2", replies: [.more("_", under: a2, depth: 2)]),
      .more("more1", under: ThingID(.comment, "a"), count: 3, children: ["x", "y", "z"]),
    ])])
    let rows = CommentTree.rows(for: thread)
    #expect(rows.map(\.id) == ["at1-top", "at1", "a1t1", "a1t1-continue", "a2t1", "a2t1-continue", "more1more", "at1-bottom"])
    #expect(rows[3].kind == .continueThread(from: a1, depth: 2))
    #expect(rows[6].kind == .more(MoreComments(id: "more1", parent_id: "t1_a", depth: 1, count: 3, children: ["x", "y", "z"])))
    #expect(thread.comments.map(\.identity.bareID) == ["a", "a1", "a2"])
  }
}

struct CommentDataTests {
  @Test func decodesHiddenScores() throws {
    let hidden = try JSONDecoder().decode(CommentData.self, from: Data(#"{"id":"abc","author":"someone","body":"","ups":1,"score_hidden":true}"#.utf8))
    #expect(hidden.score_hidden == true)
    let shown = try JSONDecoder().decode(CommentData.self, from: Data(#"{"id":"def","author":"someone","body":"","ups":12}"#.utf8))
    #expect(shown.score_hidden == nil)
  }

  @MainActor
  @Test func aPostAtItsTopHasNoCommentToReturnTo() throws {
    let session = PostSession(account: nil, sort: .confidence)
    session.thread = CommentThread([.comment("first"), .comment("second")])
    let row = try #require(CommentTree.rows(for: session.thread).first)
    session.rowShown(row.id)
    session.saveScrollAnchor(atTop: true)
    #expect(session.scrollAnchorRowID() == nil)
    session.saveScrollAnchor(atTop: false)
    #expect(session.scrollAnchorRowID() == row.id)
  }

  @MainActor
  @Test func commentJumpNavigatorFindsNewCommentsAndSkipsActiveUser() {
    let thread = CommentThread([
      .comment("c1", author: "alice", replies: [.comment("c2", author: "bob"), .comment("c3", author: "CurrentUser")]),
      .comment("c4", author: "carol"),
    ])
    let c1 = thread.comment("c1"), c2 = thread.comment("c2"), c3 = thread.comment("c3"), c4 = thread.comment("c4")

    let targets = CommentJumpNavigator.targetIDs(
      in: thread,
      mode: .newComments,
      seenCommentIDs: ["c1"],
      activeUsername: "currentuser",
    )
    #expect(targets == [c2.id, c4.id])
    #expect(CommentJumpNavigator.step(targets: targets, currentID: nil, direction: 1) == c2.id)
    #expect(CommentJumpNavigator.step(targets: targets, currentID: c2.id, direction: 1) == c4.id)
    #expect(CommentJumpNavigator.step(targets: targets, currentID: c4.id, direction: 1) == c2.id)
    #expect(CommentJumpNavigator.step(targets: targets, currentID: c2.id, direction: -1) == c4.id)

    let ordered = CommentJumpNavigator.orderedCommentIDs(in: thread)
    #expect(ordered == [c1.id, c2.id, c3.id, c4.id])
    #expect(CommentJumpNavigator.step(targets: targets, orderedIDs: ordered, currentID: c3.id, direction: 1) == c4.id)
    #expect(CommentJumpNavigator.step(targets: targets, orderedIDs: ordered, currentID: c3.id, direction: -1) == c2.id)

    #expect(CommentJumpNavigator.targetIDs(in: thread, mode: .newComments, seenCommentIDs: nil, activeUsername: "currentuser").isEmpty)
    #expect(CommentJumpNavigator.targetIDs(in: thread, mode: .newComments, seenCommentIDs: [], activeUsername: "currentuser") == [c1.id, c2.id, c4.id])

    let session = PostSession(account: nil, sort: .confidence)
    session.thread = thread
    session.rowShown(c3.id)
    session.rowShown(c4.id)
    #expect(session.firstVisibleCommentID() == c3.id)
  }

  @Test func commentsSectionSettingsDecodesLegacyPayloadWithDefaultJumpMode() throws {
    let legacy = Data(#"{"collapseAutoModerator":true,"commentSkipper":true}"#.utf8)
    let decoded = try JSONDecoder().decode(CommentsSectionDefSettings.self, from: legacy)
    #expect(decoded.collapseAutoModerator)
    #expect(decoded.commentSkipper)
    #expect(decoded.commentSkipperMode == .threads)
  }

  @MainActor
  @Test func disabledCommentSortChangesStayInTheOpenPost() {
    let previous = Defaults[.PostPageDefSettings]
    defer { Defaults[.PostPageDefSettings] = previous }
    Defaults[.PostPageDefSettings] = PostPageDefSettings()
    let post = Post(id: "example")
    let session = PostSession(account: nil, sort: .confidence)
    session.selectSort(.top, for: post.id)
    #expect(session.sort == .top)
    #expect(Defaults[.PostPageDefSettings].postSorts.isEmpty)

    Defaults[.PostPageDefSettings].perPostSort = true
    session.selectSort(.new, for: post.id)
    #expect(PostView.initialSort(for: post) == .new)
    Defaults[.PostPageDefSettings].perPostSort = false
    session.selectSort(.old, for: post.id)
    #expect(PostView.initialSort(for: post) == Defaults[.CommentsSectionDefSettings].preferredSort)
    #expect(Defaults[.PostPageDefSettings].postSorts[post.id] == .new)
  }

  @Test func postPageSettingsKeepSavedValuesAndDefaultToFloatingActions() throws {
    var saved = PostPageDefSettings()
    saved.blurNSFW = true
    saved.perPostSort = true
    saved.postSorts = ["abc": .new]
    saved.showUpVoteRatio = false
    saved.floatingActions = false
    var payload = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any])
    #expect(try JSONDecoder().decode(PostPageDefSettings.self, from: JSONSerialization.data(withJSONObject: payload)) == saved)

    payload["floatingActions"] = nil
    let legacy = try JSONDecoder().decode(PostPageDefSettings.self, from: JSONSerialization.data(withJSONObject: payload))
    #expect(legacy.blurNSFW && legacy.perPostSort && !legacy.showUpVoteRatio)
    #expect(legacy.postSorts["abc"] == .new)
    #expect(legacy.floatingActions)
  }

  @Test func absoluteTimestampFormatsDeterministicUTCDate() throws {
    let formatted = try absoluteTimestamp(1_700_000_000, locale: Locale(identifier: "en_US_POSIX"), timeZone: #require(TimeZone(secondsFromGMT: 0)))
    #expect(formatted.contains("2023"))
    #expect(formatted.contains("Nov 14"))
  }
}
