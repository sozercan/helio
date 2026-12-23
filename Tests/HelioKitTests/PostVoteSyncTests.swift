import Foundation
import Testing
@testable import HelioKit

@MainActor
struct PostVoteSyncTests {
  private final class Clock: @unchecked Sendable {
    var now = Date(timeIntervalSince1970: 1_000_000)
  }

  private let account = UUID()

  private func data(likes: Bool?, ups: Int) -> PostData {
    var data = postSampleData
    data.likes = likes
    data.ups = ups
    return data
  }

  @Test func aRefreshWithAnOlderVoteKeepsTheUsersVote() {
    let clock = Clock()
    let sync = PostVoteSync(now: { clock.now })
    sync.record(true, for: postSampleData.id, by: account)

    let refreshed = sync.reconciled(data(likes: nil, ups: 10), for: account)
    #expect(refreshed.likes == true)
    #expect(refreshed.ups == 11)

    let flipped = sync.reconciled(data(likes: false, ups: 10), for: account)
    #expect(flipped.likes == true)
    #expect(flipped.ups == 12)

    let agreeing = sync.reconciled(data(likes: true, ups: 40), for: account)
    #expect(agreeing.ups == 40)
  }

  @Test func theVoteIsOnlyHeldBrieflyAndOnlyForTheAccountThatCastIt() {
    let clock = Clock()
    let sync = PostVoteSync(now: { clock.now })
    let vote = sync.record(false, for: postSampleData.id, by: account)
    sync.confirm(vote, for: postSampleData.id)

    #expect(sync.reconciled(data(likes: nil, ups: 10), for: UUID()).likes == nil)
    #expect(sync.reconciled(data(likes: nil, ups: 10), for: account).likes == false)

    clock.now += PostVoteSync.holdTime + 1
    #expect(sync.reconciled(data(likes: nil, ups: 10), for: account).likes == nil)
  }

  @Test func aRejectedVoteFallsBackToTheVoteBeforeIt() {
    let sync = PostVoteSync()
    let first = sync.record(true, for: postSampleData.id, by: account, replacing: false)
    #expect(sync.fail(first, for: postSampleData.id) == PostVoteSync.Fallback(likes: false))
    #expect(sync.reconciled(data(likes: nil, ups: 10), for: account).likes == nil)

    let confirmed = sync.record(true, for: postSampleData.id, by: account)
    sync.confirm(confirmed, for: postSampleData.id)
    let rejected = sync.record(false, for: postSampleData.id, by: account, replacing: true)
    #expect(sync.fail(rejected, for: postSampleData.id) == PostVoteSync.Fallback(likes: true))
    #expect(sync.reconciled(data(likes: nil, ups: 10), for: account).likes == true)
  }

  @Test func twoFailedVotesEndAtTheStateBeforeEither() {
    let sync = PostVoteSync()
    let up = sync.record(true, for: postSampleData.id, by: account, replacing: nil)
    let down = sync.record(false, for: postSampleData.id, by: account, replacing: true)

    #expect(sync.fail(down, for: postSampleData.id) == PostVoteSync.Fallback(likes: true))
    #expect(sync.fail(up, for: postSampleData.id) == PostVoteSync.Fallback(likes: nil))
    #expect(sync.reconciled(data(likes: false, ups: 10), for: account).likes == false)
  }

  @Test func anOlderVoteFailingBehindANewerOneChangesNothingShown() {
    let sync = PostVoteSync()
    let up = sync.record(true, for: postSampleData.id, by: account, replacing: nil)
    let down = sync.record(false, for: postSampleData.id, by: account, replacing: true)
    sync.confirm(down, for: postSampleData.id)

    #expect(sync.fail(up, for: postSampleData.id) == nil)
    #expect(sync.reconciled(data(likes: nil, ups: 10), for: account).likes == false)
  }

  @Test func aConfirmedVoteRetiresOlderPendingOnes() {
    let sync = PostVoteSync()
    let up = sync.record(true, for: postSampleData.id, by: account, replacing: nil)
    let down = sync.record(false, for: postSampleData.id, by: account, replacing: true)
    sync.confirm(down, for: postSampleData.id)

    #expect(sync.reconciled(data(likes: true, ups: 10), for: account).likes == false)
    sync.confirm(up, for: postSampleData.id)
    #expect(sync.reconciled(data(likes: true, ups: 10), for: account).likes == false)
  }

  @Test func aConfirmedRemovalIsWhatAFailedVoteFallsBackTo() {
    let sync = PostVoteSync()
    let removal = sync.record(nil, for: postSampleData.id, by: account, replacing: true)
    sync.confirm(removal, for: postSampleData.id)
    let down = sync.record(false, for: postSampleData.id, by: account, replacing: nil)

    #expect(sync.fail(down, for: postSampleData.id) == PostVoteSync.Fallback(likes: nil))
    #expect(sync.reconciled(data(likes: true, ups: 10), for: account).likes == nil)
  }

  @Test func eachAccountKeepsItsOwnVote() {
    let second = UUID()
    let sync = PostVoteSync()
    sync.record(true, for: postSampleData.id, by: account)
    let failing = sync.record(false, for: postSampleData.id, by: second, replacing: nil)

    #expect(sync.reconciled(data(likes: nil, ups: 10), for: account).likes == true)
    #expect(sync.reconciled(data(likes: nil, ups: 10), for: second).likes == false)

    #expect(sync.fail(failing, for: postSampleData.id) == PostVoteSync.Fallback(likes: nil))
    #expect(sync.reconciled(data(likes: nil, ups: 10), for: account).likes == true)
  }

  @Test func aPostShownAfterAVotePicksItUp() {
    var data = postSampleData
    data.likes = nil
    data.ups = 10
    let sync = PostVoteSync()
    let post = Post(id: data.id)
    post.data = data
    sync.record(true, for: data.id, by: account)

    post.joinVoteSync(sync, for: account)
    #expect(post.data?.likes == true)
    #expect(post.data?.ups == 11)
  }

  @Test func aVoteReachesOnlyTheCopiesShownToTheSameAccount() {
    let sync = PostVoteSync()
    let a = Post(id: postSampleData.id)
    let b = Post(id: postSampleData.id)
    let elsewhere = Post(id: postSampleData.id)
    let other = Post(id: "other")
    sync.register(a, for: account)
    sync.register(b, for: account)
    sync.register(a, for: account)
    sync.register(elsewhere, for: UUID())
    sync.register(other, for: account)
    #expect(Set(sync.shown(postSampleData.id, to: account).map(ObjectIdentifier.init)) == [ObjectIdentifier(a), ObjectIdentifier(b)])
  }
}
