import CoreData
import Foundation
import Testing
@testable import HelioKit

@MainActor
struct ThingMarksTests {
  private final class Clock: @unchecked Sendable {
    var now = Date(timeIntervalSince1970: 1_000_000)
  }

  private let thing = postSampleData.identity
  private let account: ThingMarks.Account
  private let other: ThingMarks.Account

  init() throws {
    account = try #require(RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant-a").authorizationID)
    other = try #require(RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant-b").authorizationID)
  }

  private func data(likes: Bool?, ups: Int) -> PostData {
    var data = postSampleData
    data.likes = likes
    data.ups = ups
    return data
  }

  private func post(_ id: String = postSampleData.id, in marks: ThingMarks, for account: ThingMarks.Account) -> Post {
    let post = Post(id: id)
    post.data = data(likes: nil, ups: 10)
    marks.join(post, for: account)
    return post
  }

  @Test func aRefreshWithAnOlderVoteKeepsTheUsersVote() {
    let marks = ThingMarks()
    _ = marks.record(.likes, true, replacing: nil, for: thing, by: account)

    let refreshed = marks.reconciled(data(likes: nil, ups: 10), for: account)
    #expect(refreshed.likes == true)
    #expect(refreshed.ups == 11)

    let flipped = marks.reconciled(data(likes: false, ups: 10), for: account)
    #expect(flipped.likes == true)
    #expect(flipped.ups == 12)

    #expect(marks.reconciled(data(likes: true, ups: 40), for: account).ups == 40)
  }

  @Test func theVoteIsOnlyHeldBrieflyAndOnlyForTheAccountThatCastIt() {
    let clock = Clock()
    let marks = ThingMarks(now: { clock.now })
    let vote = marks.record(.likes, false, replacing: nil, for: thing, by: account)
    marks.confirm(.likes, vote, for: thing, by: account)

    #expect(marks.reconciled(data(likes: nil, ups: 10), for: other).likes == nil)
    #expect(marks.reconciled(data(likes: nil, ups: 10), for: nil).likes == nil)
    #expect(marks.reconciled(data(likes: nil, ups: 10), for: account).likes == false)

    clock.now += ThingMarks.holdTime + 1
    #expect(marks.reconciled(data(likes: nil, ups: 10), for: account).likes == nil)

    let late = marks.record(.likes, nil, replacing: true, for: thing, by: account)
    #expect(marks.fail(.likes, late, for: thing, by: account) == .some(true))
  }

  @Test func aRejectedVoteFallsBackToTheVoteBeforeIt() {
    let marks = ThingMarks()
    let first = marks.record(.likes, true, replacing: false, for: thing, by: account)
    #expect(marks.fail(.likes, first, for: thing, by: account) == .some(false))
    #expect(marks.reconciled(data(likes: nil, ups: 10), for: account).likes == nil)

    let confirmed = marks.record(.likes, true, replacing: nil, for: thing, by: account)
    marks.confirm(.likes, confirmed, for: thing, by: account)
    let rejected = marks.record(.likes, false, replacing: true, for: thing, by: account)
    #expect(marks.fail(.likes, rejected, for: thing, by: account) == .some(true))
    #expect(marks.reconciled(data(likes: nil, ups: 10), for: account).likes == true)
  }

  @Test func twoFailedVotesEndAtTheStateBeforeEither() {
    let marks = ThingMarks()
    let up = marks.record(.likes, true, replacing: nil, for: thing, by: account)
    let down = marks.record(.likes, false, replacing: true, for: thing, by: account)

    #expect(marks.fail(.likes, down, for: thing, by: account) == .some(true))
    #expect(marks.fail(.likes, up, for: thing, by: account) == .some(nil))
    #expect(marks.reconciled(data(likes: false, ups: 10), for: account).likes == false)
  }

  @Test func aConfirmedVoteRetiresOlderPendingOnes() {
    let marks = ThingMarks()
    let up = marks.record(.likes, true, replacing: nil, for: thing, by: account)
    let down = marks.record(.likes, false, replacing: true, for: thing, by: account)
    marks.confirm(.likes, down, for: thing, by: account)

    marks.confirm(.likes, up, for: thing, by: account)
    #expect(marks.fail(.likes, up, for: thing, by: account) == nil)
    #expect(marks.reconciled(data(likes: true, ups: 10), for: account).likes == false)
  }

  @Test func aConfirmedRemovalIsWhatAFailedVoteFallsBackTo() {
    let marks = ThingMarks()
    let removal = marks.record(.likes, nil, replacing: true, for: thing, by: account)
    marks.confirm(.likes, removal, for: thing, by: account)
    let down = marks.record(.likes, false, replacing: nil, for: thing, by: account)

    #expect(marks.fail(.likes, down, for: thing, by: account) == .some(nil))
    #expect(marks.reconciled(data(likes: true, ups: 10), for: account).likes == nil)
  }

  @Test func aChangeReachesEveryCopyShownToTheSameAccount() async {
    let marks = ThingMarks()
    let copies = [post(in: marks, for: account), post(in: marks, for: account)]
    let elsewhere = post(in: marks, for: other), unrelated = post("other", in: marks, for: account)

    #expect(await marks.change(.saved, of: copies[0], to: true, by: account) { true })
    #expect(await marks.change(.likes, of: copies[0], to: true, by: account) { true })
    #expect(copies.map { $0.data?.saved } == [true, true])
    #expect(copies.map { $0.data?.ups } == [11, 11])
    #expect([elsewhere, unrelated].map { $0.data?.saved } == [false, false])
    #expect([elsewhere, unrelated].map { $0.data?.ups } == [10, 10])

    #expect(await !marks.change(.saved, of: copies[1], to: false, by: account) { false })
    #expect(copies.map { $0.data?.saved } == [true, true])
    #expect(marks.reconciled(data(likes: nil, ups: 10), for: account).saved)
  }

  @Test func anOlderFailureDoesNotUndoALaterChangeToAComment() async {
    let marks = ThingMarks()
    let comment = HelioKit.Comment(data: CommentData(id: "abc"))
    comment.data?.ups = 10
    let copy = HelioKit.Comment(data: CommentData(id: "abc"))
    copy.data?.ups = 10
    marks.join(copy, for: account)
    let account = account

    let upvoted = await marks.change(.likes, of: comment, to: true, by: account) {
      #expect(await marks.change(.likes, of: comment, to: false, by: account) { true })
      return false
    }
    let saved = await marks.change(.saved, of: comment, to: true, by: account) {
      #expect(await marks.change(.saved, of: comment, to: false, by: account) { true })
      #expect(await marks.change(.saved, of: comment, to: true, by: account) { true })
      return false
    }
    #expect(!upvoted && !saved)
    for shown in [comment, copy] {
      #expect(shown.data?.likes == false)
      #expect(shown.data?.ups == 9)
      #expect(shown.data?.saved == true)
    }
  }

  @Test func aCopyMadeOffTheMainThreadPicksUpAChangeItMissed() async {
    let marks = ThingMarks()
    let post = Post(id: thing.bareID)
    post.data = data(likes: nil, ups: 10)
    _ = marks.record(.likes, true, replacing: nil, for: thing, by: account)
    let account = account
    await Task.detached { marks.join(post, for: account) }.value
    await Task { @MainActor in }.value
    #expect(post.data?.likes == true)
    #expect(post.data?.ups == 11)
  }

  private func readMarks() throws -> (ThingMarks, NSManagedObjectContext) {
    let context = try PersistenceController(managedObjectModel: helioModel("Helio 2", entity: "SeenPost"), storeURL: nil, inMemory: true).primaryBGContext
    return (ThingMarks(store: SeenPostStore(context: { context })), context)
  }

  private func rows(in context: NSManagedObjectContext) async throws -> [String: ReadMark] {
    try await context.perform {
      let rows = try context.fetch(SeenPost.fetchRequest())
      return Dictionary(uniqueKeysWithValues: rows.map { ($0.postID ?? "", ReadMark(commentCount: Int($0.numComments), commentIDs: $0.seenComments)) })
    }
  }

  @Test func aReadPostLooksReadInEveryCopyAndAfterRelaunch() async throws {
    let (marks, context) = try readMarks()
    let copies = [post(in: marks, for: account), post(in: marks, for: other)]
    let id = postSampleData.id

    marks.updateRead(id) { $0 = ReadMark(commentCount: 42) }
    marks.showRead(id)
    #expect(copies.map(\.isRead) == [true, true])
    #expect(copies[0].newCommentsCount == 0)
    var stored = try await rows(in: context)
    #expect(stored == [id: ReadMark(commentCount: 42)])

    let relaunched = ThingMarks(store: SeenPostStore(context: { context }))
    relaunched.loadReads(of: [postSampleData])
    #expect(relaunched.read(id) == ReadMark(commentCount: 42))

    marks.updateRead(id) { $0 = nil }
    marks.showRead(id)
    #expect(copies.map(\.isRead) == [false, false])
    stored = try await rows(in: context)
    #expect(stored.isEmpty)
  }

  @Test func savedRowsKeepTheirMeaning() async throws {
    let (marks, context) = try readMarks()
    try await context.perform {
      for (id, comments) in [("opened", "c1,c2"), ("unopened", nil)] as [(String, String?)] {
        let row = NSEntityDescription.insertNewObject(forEntityName: "SeenPost", into: context) as? SeenPost
        row?.postID = id
        row?.numComments = comments == nil ? 0 : 2
        row?.seenComments = comments
      }
      try context.save()
    }
    #expect(marks.read("opened") == ReadMark(commentCount: 2, commentIDs: "c1,c2"))
    #expect(marks.read("unopened") == ReadMark(commentCount: 0))
    #expect(marks.read("never") == nil)
  }

  @Test func readingAPostLoadedElsewhereSurvivesALaterFeedLoad() async throws {
    let (marks, context) = try readMarks()
    marks.loadReads(of: [postSampleData])
    marks.updateRead(postSampleData.id) { $0 = ReadMark(commentCount: 5) }
    marks.loadReads(of: [postSampleData])
    #expect(marks.read(postSampleData.id) == ReadMark(commentCount: 5))

    marks.forgetReads()
    #expect(marks.read(postSampleData.id) == nil)
    _ = try await rows(in: context)
  }
}

@MainActor
@Suite(.serialized)
struct PostReadStateTests {
  @Test func theReadToggleDoesWhatItShows() {
    let post = Post(data: PostData.fixture(id: "toggle"), fetchAvatar: false)
    let elsewhere = Post(data: PostData.fixture(id: "toggle"), fetchAvatar: false)
    defer { ThingMarks.shared.forgetReads() }
    #expect(!post.isRead)

    post.markRead()
    #expect(elsewhere.isRead)
    #expect(elsewhere.newCommentsCount == 0)
    #expect(Post(data: PostData.fixture(id: "toggle"), fetchAvatar: false).isRead)

    elsewhere.markRead(!elsewhere.isRead)
    #expect(!post.isRead)
  }

  @Test func everyKindOfListShowsReadPostsAsRead() {
    defer { ThingMarks.shared.forgetReads() }
    Post(data: PostData.fixture(id: "listed"), fetchAvatar: false).markRead()
    let rows = RedditEntityType.rows([.second(CommentData(id: "c1")), .first(.fixture(id: "listed")), .first(.fixture(id: "new"))], account: nil, surface: .fixture())
    #expect(rows.map(\.id) == ["t1_c1", "listed", "new"])
    #expect(rows.map {
      if case let .post(post) = $0 {
        post.isRead
      } else {
        false
      }
    } == [false, true, false])
  }

  @Test func aPostOpenedBeforeItLoadsIsNotMarkedYet() {
    let post = Post(id: "pending")
    post.markRead()
    #expect(!post.isRead)
    #expect(post.helioData?.pendingVisit != nil)
  }
}
