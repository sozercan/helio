import Foundation
import Testing
@testable import HelioKit

@MainActor
private final class FakeInbox {
  var announced: [Bool] = []
  var completes = true
  var holding = false
  private var held: [CheckedContinuation<Void, Never>] = []

  func perform(_ announce: Bool) async -> Bool {
    announced.append(announce)
    if holding {
      await withCheckedContinuation { held.append($0) }
    }
    return completes
  }

  func release() {
    holding = false
    let waiting = held
    held = []
    waiting.forEach { $0.resume() }
  }
}

@MainActor
struct InboxCheckRunnerTests {
  private func settle() async {
    for _ in 0 ..< 20 {
      await Task.yield()
    }
  }

  @Test func aForegroundCheckWaitsFiveMinutesAfterACompleteCheck() async {
    let inbox = FakeInbox()
    var clock = Date(timeIntervalSince1970: 1_000_000)
    let runner = InboxCheckRunner(now: { clock }, perform: inbox.perform)

    await runner.checkIfStale()
    clock += 4 * 60
    await runner.checkIfStale()
    #expect(inbox.announced.count == 1)

    clock += 60 + 1
    await runner.checkIfStale()
    #expect(inbox.announced == [false, false])
  }

  @Test func anIncompleteCheckDoesNotHoldTheNextForegroundCheck() async {
    let inbox = FakeInbox()
    inbox.completes = false
    let runner = InboxCheckRunner(perform: inbox.perform)

    await runner.checkIfStale()
    await runner.checkIfStale()

    #expect(inbox.announced.count == 2)
  }

  @Test func aForegroundCheckDuringARunningCheckSharesIt() async {
    let inbox = FakeInbox()
    inbox.holding = true
    let runner = InboxCheckRunner(perform: inbox.perform)

    let background = Task { await runner.check(announce: true) }
    await settle()
    let foreground = Task { await runner.checkIfStale() }
    await settle()
    inbox.release()
    await background.value
    await foreground.value

    #expect(inbox.announced == [true])
  }

  @Test func checksDuringARunningCheckQueueOneFollowUp() async {
    let inbox = FakeInbox()
    inbox.holding = true
    let runner = InboxCheckRunner(perform: inbox.perform)

    let first = Task { await runner.check(announce: false) }
    await settle()
    let second = Task { await runner.check(announce: true) }
    let third = Task { await runner.check(announce: false) }
    await settle()
    inbox.release()
    await first.value
    await second.value
    await third.value

    #expect(inbox.announced == [false, true])
  }
}
