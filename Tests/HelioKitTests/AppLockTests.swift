import Testing
@testable import HelioKit

@MainActor
struct AppLockTests {
  @MainActor
  private final class Device {
    var isEnabled = true
    private(set) var prompts = 0
    private var answers: [CheckedContinuation<AppLock.Outcome, Never>] = []

    func authenticate() async -> AppLock.Outcome {
      prompts += 1
      return await withCheckedContinuation { answers.append($0) }
    }

    func answer(_ outcome: AppLock.Outcome, on lock: AppLock) async {
      while answers.isEmpty {
        await Task.yield()
      }
      answers.removeFirst().resume(returning: outcome)
      for _ in 0 ..< 20 {
        await Task.yield()
      }
    }
  }

  private let device = Device()

  private func lock() -> AppLock {
    AppLock(isEnabled: { device.isEnabled }, authenticate: device.authenticate)
  }

  private func unlocked() async -> AppLock {
    let lock = lock()
    lock.appBecameActive()
    await device.answer(.success, on: lock)
    return lock
  }

  @Test func startsLockedAndAsksOnce() async {
    let lock = lock()
    #expect(lock.state == .locked)
    #expect(lock.covers(activeScene: true))
    lock.appBecameActive()
    #expect(lock.state == .authenticating)
    #expect(lock.covers(activeScene: true))
    lock.appResignedActive()
    await device.answer(.success, on: lock)
    #expect(lock.state == .unlocked)
    #expect(!lock.covers(activeScene: true))
    lock.appBecameActive()
    #expect(lock.state == .unlocked)
    #expect(device.prompts == 1)
  }

  @Test func aCancelledPromptStaysLockedUntilRetried() async {
    let lock = lock()
    lock.appBecameActive()
    lock.appResignedActive()
    await device.answer(.failure, on: lock)
    lock.appBecameActive()
    #expect(lock.state == .locked)
    #expect(lock.covers(activeScene: true))
    #expect(device.prompts == 1)

    lock.retry()
    await device.answer(.success, on: lock)
    #expect(device.prompts == 2)
    #expect(lock.state == .unlocked)
  }

  @Test func leavingLocksAndReturningAsksAgain() async {
    let lock = await unlocked()
    lock.appResignedActive()
    #expect(lock.state == .locked)
    lock.appEnteredBackground()
    lock.appBecameActive()
    await device.answer(.failure, on: lock)
    #expect(lock.state == .locked)
    lock.appResignedActive()
    lock.appBecameActive()
    await device.answer(.success, on: lock)
    #expect(lock.state == .unlocked)
    #expect(device.prompts == 3)
  }

  @Test func leavingDuringThePromptIgnoresItsAnswer() async {
    let lock = lock()
    lock.appBecameActive()
    lock.appResignedActive()
    lock.appEnteredBackground()
    #expect(lock.state == .locked)
    await device.answer(.success, on: lock)
    #expect(lock.state == .locked)
    lock.appBecameActive()
    await device.answer(.success, on: lock)
    #expect(lock.state == .unlocked)
    #expect(device.prompts == 2)
  }

  @Test func actionsWaitForTheUnlockAndKeepTheirOrder() async {
    let lock = lock()
    var ran: [Int] = []
    lock.whenUnlocked { ran.append(1) }
    lock.appBecameActive()
    lock.whenUnlocked { ran.append(2) }
    await device.answer(.failure, on: lock)
    #expect(ran.isEmpty)
    lock.retry()
    await device.answer(.success, on: lock)
    #expect(ran == [1, 2])
    lock.whenUnlocked { ran.append(3) }
    #expect(ran == [1, 2, 3])
  }

  @Test func aDeviceWithoutAPasscodeIsNotLockedOut() async {
    let lock = lock()
    lock.appBecameActive()
    await device.answer(.unavailable, on: lock)
    #expect(lock.state == .unlocked)
  }

  @Test func withTheSettingOffNothingIsLockedOrCovered() {
    device.isEnabled = false
    let lock = lock()
    #expect(lock.state == .unlocked)
    lock.appResignedActive()
    lock.appEnteredBackground()
    #expect(!lock.covers(activeScene: false))
    lock.appBecameActive()
    #expect(device.prompts == 0)

    device.isEnabled = true
    #expect(lock.state == .unlocked)
    #expect(lock.covers(activeScene: false))
    lock.appResignedActive()
    #expect(lock.state == .locked)
  }
}
