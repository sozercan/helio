import CoreData
import Nuke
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
        .environment(
          \.whatsNew,
          WhatsNewEnvironment(currentVersion: .current(), whatsNewCollection: getCurrentChangelog()),
        )
        .task { configureImagePipeline() }
      #if targetEnvironment(macCatalyst)
        .task { MacUpdater.shared.start() }
      #endif
    }
    .commands { NavCommands() }
  }
}

@MainActor private var imagePipelineConfigured = false

@MainActor private func configureImagePipeline() {
  guard !imagePipelineConfigured else { return }
  imagePipelineConfigured = true
  ImagePipeline.shared = ImagePipeline(configuration: .withDataCache(name: imageDataCacheName, sizeLimit: 1024 * 1024 * 300))
}

private struct WindowRoot: View {
  let route: WindowRoute?
  @State private var window = WindowState.claim()

  var body: some View {
    AppContent(window: window)
      .windowState(window)
      .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
      .task(id: route) { window.open(route) }
  }
}
