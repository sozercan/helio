import CoreData
import SwiftUI
import WhatsNewKit

let imageDataCacheName = "com.sertacozercan.helio.datacache"

public struct HelioScene: Scene {
  let persistenceController = PersistenceController.shared

  public init() {
    CredentialSync.adoptLegacyChoice()
    SubredditFeedDefSettings.migrateStored()
  }

  public var body: some Scene {
    WindowGroup(for: WindowRoute.self) { $route in
      WindowRoot(route: route)
        .trackContentTextScale()
        .environment(\.managedObjectContext, persistenceController.container.viewContext)
        .environment(\.primaryBGContext, persistenceController.primaryBGContext)
    }
    .commands { NavCommands() }
  }
}

private struct WindowRoot: View {
  let route: WindowRoute?
  @State private var window = WindowState.claim()

  private static let whatsNew = WhatsNewEnvironment(currentVersion: .current(), whatsNewCollection: getCurrentChangelog())
  private static let nothingNew = WhatsNewEnvironment(currentVersion: .current(), whatsNewCollection: [])

  var body: some View {
    AppContent(window: window)
      .windowState(window)
      .environment(\.whatsNew, AppCoordinator.shared.isHost(window) ? Self.whatsNew : Self.nothingNew)
      .onAppear { AppCoordinator.shared.windowOpened(window) }
      .task { AppCoordinator.shared.start() }
      .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
      .task(id: route) { window.open(route) }
  }
}
