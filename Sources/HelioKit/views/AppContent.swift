import Defaults
import SwiftUI

struct AppContent: View {
  let window: WindowState
  @Environment(\.scenePhase) var scenePhase
  @Environment(\.managedObjectContext) private var managedObjectContext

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
    .environment(\.useTheme, InMemoryTheme.shared.currentTheme)
    .environment(\.enableSwipeAnywhere, behaviorDefSettings.enableSwipeAnywhere)
    .readsWindowMetrics()
    .onAppear {
      Defaults[.ThemesDefSettings].themesPresets = Defaults[.ThemesDefSettings].themesPresets.filter { $0.id != "default" }
    }
    .onChange(of: InMemoryTheme.shared.currentTheme, initial: false) { old, new in
      restartAlert = new.general.needsRestart(from: old.general)
    }
    .alert("Restart required", isPresented: $restartAlert) {
      Button("Gotcha!", role: .cancel) {
        restartAlert = false
      }
    } message: {
      Text("This theme changes a few settings (like the visuals of tab/nav bars) that requires an app restart to take effect.")
    }
    .onChange(of: scenePhase) { _, newPhase in
      switch newPhase {
      case .active:
        window.performPendingQuickAction()
      case .background:
        QuickAction.updateShortcutItems(context: managedObjectContext)
      default:
        break
      }
    }
    .preferredColorScheme(appearanceDefSettings.colorScheme.colorScheme)
  }
}
