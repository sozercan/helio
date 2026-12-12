import Foundation
import Synchronization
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
    let account = account
    let sync = PostVoteSync(now: { clock.now }, accountID: { account })
    sync.record(true, for: postSampleData.id)

    let refreshed = sync.reconciled(data(likes: nil, ups: 10))
    #expect(refreshed.likes == true)
    #expect(refreshed.ups == 11)

    let flipped = sync.reconciled(data(likes: false, ups: 10))
    #expect(flipped.likes == true)
    #expect(flipped.ups == 12)

    let agreeing = sync.reconciled(data(likes: true, ups: 40))
    #expect(agreeing.ups == 40)
  }

  @Test func theVoteIsOnlyHeldBrieflyAndOnlyForTheAccountThatCastIt() {
    let clock = Clock()
    let current = Mutex(account)
    let sync = PostVoteSync(now: { clock.now }, accountID: { current.withLock { $0 } })
    sync.record(false, for: postSampleData.id)

    current.withLock { $0 = UUID() }
    #expect(sync.reconciled(data(likes: nil, ups: 10)).likes == nil)

    current.withLock { $0 = account }
    clock.now += PostVoteSync.holdTime + 1
    #expect(sync.reconciled(data(likes: nil, ups: 10)).likes == nil)
  }

  @Test func aRejectedVoteIsForgottenUnlessANewerOneReplacedIt() {
    let account = account
    let sync = PostVoteSync(accountID: { account })
    let first = sync.record(true, for: postSampleData.id)
    #expect(sync.forget(first, for: postSampleData.id))
    #expect(sync.reconciled(data(likes: nil, ups: 10)).likes == nil)

    let rejected = sync.record(true, for: postSampleData.id)
    sync.record(false, for: postSampleData.id)
    #expect(!sync.forget(rejected, for: postSampleData.id))
    #expect(sync.reconciled(data(likes: nil, ups: 10)).likes == false)
  }

  @Test func eachAccountKeepsItsOwnVote() {
    let first = account
    let second = UUID()
    let current = Mutex(first)
    let sync = PostVoteSync(accountID: { current.withLock { $0 } })
    sync.record(true, for: postSampleData.id)
    current.withLock { $0 = second }
    sync.record(false, for: postSampleData.id)

    #expect(sync.reconciled(data(likes: nil, ups: 10)).likes == false)
    current.withLock { $0 = first }
    #expect(sync.reconciled(data(likes: nil, ups: 10)).likes == true)
  }

  @Test func aVoteThatFailsAfterAnAccountSwitchDoesNotRollBack() {
    let first = account
    let current = Mutex(first)
    let sync = PostVoteSync(accountID: { current.withLock { $0 } })
    let pending = sync.record(true, for: postSampleData.id)
    current.withLock { $0 = UUID() }
    sync.record(false, for: postSampleData.id)

    #expect(!sync.forget(pending, for: postSampleData.id))
    #expect(sync.reconciled(data(likes: nil, ups: 10)).likes == false)
    current.withLock { $0 = first }
    #expect(sync.reconciled(data(likes: nil, ups: 10)).likes == nil)
  }

  @Test func aPostShownAfterAVotePicksItUp() {
    var data = postSampleData
    data.likes = nil
    data.ups = 10
    let account = account
    let sync = PostVoteSync(accountID: { account })
    let post = Post(id: data.id)
    post.data = data
    sync.record(true, for: data.id)

    post.joinVoteSync(sync)
    #expect(post.data?.likes == true)
    #expect(post.data?.ups == 11)
  }

  @Test func everyLoadedCopyOfAPostIsFound() {
    let sync = PostVoteSync()
    let a = Post(id: postSampleData.id)
    let b = Post(id: postSampleData.id)
    let other = Post(id: "other")
    sync.register(a)
    sync.register(b)
    sync.register(a)
    sync.register(other)
    #expect(sync.copies(of: postSampleData.id, except: a).map(ObjectIdentifier.init) == [ObjectIdentifier(b)])
  }
}
