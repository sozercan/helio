import Foundation

@MainActor
final class EarlyRequests<Request: Hashable & Sendable, Response: Sendable> {
  private struct Pending {
    let task: Task<Response, Never>
    let started: Date
    let returnsBefore: Int
    var openers: Set<String>
  }

  private var pending: [Request: Pending] = [:]
  private let lifetime: TimeInterval
  private let now: () -> Date
  private let sleep: @Sendable (TimeInterval) async -> Void
  private let connectionReturns: @MainActor () -> Int

  init(lifetime: TimeInterval, now: @escaping () -> Date, sleep: @escaping @Sendable (TimeInterval) async -> Void, connectionReturns: @escaping @MainActor () -> Int) {
    self.lifetime = lifetime
    self.now = now
    self.sleep = sleep
    self.connectionReturns = connectionReturns
  }

  func start(_ request: Request, from opener: String? = nil, fetch: @escaping @Sendable () async -> Response) {
    let time = now()
    cancel { _, entry in time.timeIntervalSince(entry.started) >= lifetime }
    guard pending[request] == nil else {
      if let opener {
        pending[request]?.openers.insert(opener)
      }
      return
    }
    pending[request] = Pending(task: Task.detached(priority: .userInitiated) { await fetch() }, started: time, returnsBefore: connectionReturns(), openers: opener.map { [$0] } ?? [])
    let sleep = sleep, lifetime = lifetime
    Task { [weak self] in
      await sleep(lifetime)
      self?.cancel { $0 == request && $1.started == time }
    }
  }

  func returnsBefore(_ request: Request) -> Int? {
    guard let entry = pending[request], now().timeIntervalSince(entry.started) < lifetime else { return nil }
    return entry.returnsBefore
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
    for (request, entry) in pending where entry.openers.isEmpty {
      pending[request]?.openers = [opener]
    }
  }

  func cancel(openedBy opener: String, unless isStillOpen: (Request) -> Bool) {
    let closed = Set(pending.filter { $1.openers.contains(opener) && !isStillOpen($0) }.keys)
    closed.forEach { pending[$0]?.openers.remove(opener) }
    cancel { closed.contains($0) && $1.openers.isEmpty }
  }

  private func cancel(where isUnwanted: (Request, Pending) -> Bool) {
    for (request, entry) in pending where isUnwanted(request, entry) {
      entry.task.cancel()
      pending[request] = nil
    }
  }
}
