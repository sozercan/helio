import Foundation

@MainActor
final class EarlyRequests<Request: Hashable & Sendable, Response: Sendable> {
  private struct Pending {
    let task: Task<Response, Never>
    let started: Date
    var opener: String?
  }

  private var pending: [Request: Pending] = [:]
  private let lifetime: TimeInterval
  private let now: () -> Date
  private let sleep: @Sendable (TimeInterval) async -> Void

  init(lifetime: TimeInterval, now: @escaping () -> Date, sleep: @escaping @Sendable (TimeInterval) async -> Void) {
    self.lifetime = lifetime
    self.now = now
    self.sleep = sleep
  }

  func start(_ request: Request, from opener: String? = nil, fetch: @escaping @Sendable () async -> Response) {
    let time = now()
    cancel { _, entry in time.timeIntervalSince(entry.started) >= lifetime }
    guard pending[request] == nil else {
      pending[request]?.opener = opener
      return
    }
    pending[request] = Pending(task: Task.detached(priority: .userInitiated) { await fetch() }, started: time, opener: opener)
    let sleep = sleep, lifetime = lifetime
    Task { [weak self] in
      await sleep(lifetime)
      self?.cancel { $0 == request && $1.started == time }
    }
  }

  func take(_ request: Request) -> Task<Response, Never>? {
    guard let entry = pending.removeValue(forKey: request) else { return nil }
    guard now().timeIntervalSince(entry.started) < lifetime else {
      entry.task.cancel()
      return nil
    }
    return entry.task
  }

  func adopt(by opener: String) {
    for request in pending.keys where pending[request]?.opener == nil {
      pending[request]?.opener = opener
    }
  }

  func cancel(openedBy opener: String, unless isStillOpen: (Request) -> Bool) {
    cancel { $1.opener == opener && !isStillOpen($0) }
  }

  private func cancel(where isUnwanted: (Request, Pending) -> Bool) {
    for (request, entry) in pending where isUnwanted(request, entry) {
      entry.task.cancel()
      pending[request] = nil
    }
  }
}
