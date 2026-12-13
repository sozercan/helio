import Foundation

@MainActor
final class InboxCheckRunner {
  static let foregroundInterval: TimeInterval = 5 * 60

  private let perform: @MainActor (_ announce: Bool) async -> Bool
  private let now: @MainActor () -> Date
  private var running: Task<Void, Never>?
  private var queuedAnnounce: Bool?
  private var lastComplete: Date?

  init(now: @escaping @MainActor () -> Date = Date.init, perform: @escaping @MainActor (_ announce: Bool) async -> Bool) {
    self.now = now
    self.perform = perform
  }

  func checkIfStale() async {
    if let lastComplete, now().timeIntervalSince(lastComplete) < Self.foregroundInterval {
      return
    }
    if let running {
      await running.value
      return
    }
    await check(announce: false)
  }

  func check(announce: Bool) async {
    if let running {
      queuedAnnounce = (queuedAnnounce ?? false) || announce
      await running.value
      return
    }
    let task = Task { @MainActor in
      var next: Bool? = announce
      while let announce = next {
        queuedAnnounce = nil
        if await perform(announce) {
          lastComplete = now()
        }
        next = queuedAnnounce
      }
    }
    running = task
    await task.value
    running = nil
  }

  func requeue() {
    queuedAnnounce = queuedAnnounce ?? false
  }

  func cancel() {
    running?.cancel()
    queuedAnnounce = nil
  }
}
