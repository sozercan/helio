import Foundation
import Network

@MainActor
@Observable
final class ConnectionWatch {
  static let shared = ConnectionWatch()
  static let settleTime: TimeInterval = 1

  private(set) var returns = 0
  private(set) var isOffline = false
  @ObservationIgnored private var settling: Task<Void, Never>?
  @ObservationIgnored private var monitor: NWPathMonitor?
  private let sleep: @Sendable (TimeInterval) async -> Void

  init(sleep: @escaping @Sendable (TimeInterval) async -> Void = { try? await Task.sleep(for: .seconds($0)) }) {
    self.sleep = sleep
  }

  func start() {
    guard monitor == nil else { return }
    let monitor = NWPathMonitor()
    monitor.pathUpdateHandler = { [weak self] path in
      let isSatisfied = path.status == .satisfied
      MainActor.assumeIsolated { self?.pathChanged(isSatisfied: isSatisfied) }
    }
    monitor.start(queue: .main)
    self.monitor = monitor
  }

  func pathChanged(isSatisfied: Bool) {
    guard isSatisfied else {
      if !isOffline {
        isOffline = true
      }
      settling?.cancel()
      settling = nil
      return
    }
    guard isOffline, settling == nil else { return }
    let sleep = sleep
    settling = Task { [weak self] in
      await sleep(Self.settleTime)
      guard let self, !Task.isCancelled else { return }
      settling = nil
      isOffline = false
      returns += 1
    }
  }
}
