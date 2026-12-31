import SwiftUI

private struct RetriesWhenConnectionReturns: ViewModifier {
  let canRetry: @MainActor () -> Bool
  let retry: @MainActor () async -> Void
  @Environment(\.scenePhase) private var scenePhase

  func body(content: Content) -> some View {
    let isDue = canRetry() && !ConnectionWatch.shared.isOffline && scenePhase == .active && AppLock.shared.state == .unlocked
    content.task(id: isDue) {
      guard isDue, !Task.isCancelled, !ConnectionWatch.shared.isOffline, AppLock.shared.state == .unlocked, canRetry() else { return }
      await retry()
    }
  }
}

extension View {
  func retriesWhenConnectionReturns(if canRetry: @escaping @MainActor () -> Bool, retry: @escaping @MainActor () async -> Void) -> some View {
    modifier(RetriesWhenConnectionReturns(canRetry: canRetry, retry: retry))
  }
}
