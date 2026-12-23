import Defaults
import SwiftUI

struct AppContent: View {
  let window: WindowState
  @Environment(\.scenePhase) var scenePhase

  @Default(.GeneralDefSettings) private var generalDefSettings
  @Default(.AppearanceDefSettings) private var appearanceDefSettings
  @Default(.BehaviorDefSettings) private var behaviorDefSettings

  @State private var restartAlert = false

  var body: some View {
    GlobalDestinationsProvider {
      Tabber(theme: InMemoryTheme.shared.currentTheme, window: window)
        .lightBoxPresenting()
    }
    .whatsNewSheet()
    .logOutConfirmation()
    .environment(\.screenAccount, ScreenAccount(RedditCredentialsManager.shared.selectedCredential(id: generalDefSettings.redditCredentialSelectedID)))
    .environment(\.useTheme, InMemoryTheme.shared.currentTheme)
    .environment(\.enableSwipeAnywhere, behaviorDefSettings.enableSwipeAnywhere)
    .readsWindowMetrics()
    .onChange(of: InMemoryTheme.shared.currentTheme, initial: false) { old, new in
      restartAlert = new.general.needsRestart(from: old.general) && WindowState.current === window
    }
    .alert("Restart required", isPresented: $restartAlert) {
      Button("Gotcha!", role: .cancel) {
        restartAlert = false
      }
    } message: {
      Text("This theme changes a few settings (like the visuals of tab/nav bars) that requires an app restart to take effect.")
    }
    .onChange(of: scenePhase) { _, newPhase in
      if newPhase == .active {
        window.performPendingQuickAction()
      }
    }
    .preferredColorScheme(appearanceDefSettings.colorScheme.colorScheme)
  }
}
