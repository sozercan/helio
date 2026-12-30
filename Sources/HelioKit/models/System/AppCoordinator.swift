import Defaults
import Foundation
import Nuke
import UIKit

@MainActor
@Observable
final class AppCoordinator {
  static let shared = AppCoordinator()

  private(set) var showsOnboarding = false
  private var hostID: UUID?
  @ObservationIgnored private weak var host: WindowState?
  @ObservationIgnored private let isOnScreen: @MainActor (WindowState) -> Bool
  @ObservationIgnored private var started = false
  @ObservationIgnored private var selectedAccount: UUID?
  @ObservationIgnored private var spotlightOwner: SpotlightOwner?

  private struct SpotlightOwner: Equatable {
    let account: UUID?
    let accounts: [UUID]
    let enabled: Bool
  }

  init(isOnScreen: @escaping @MainActor (WindowState) -> Bool = \.isOnScreen) {
    self.isOnScreen = isOnScreen
  }

  func isHost(_ window: WindowState) -> Bool {
    hostID == window.nav.id
  }

  func windowOpened(_ window: WindowState) {
    guard host.map(isOnScreen) != true else { return }
    setHost(window)
  }

  func windowClosed(_ window: WindowState?) {
    if let host, host !== window, isOnScreen(host) {
      return
    }
    setHost(WindowState.windows.first { $0 !== window && isOnScreen($0) })
  }

  private func setHost(_ window: WindowState?) {
    host = window
    hostID = window?.nav.id
  }

  func showOnboarding(from nav: Nav) {
    if let window = WindowState.windows.first(where: { $0.nav === nav }) {
      setHost(window)
    }
    Defaults[.GeneralDefSettings].onboardingState = .active
    showsOnboarding = true
  }

  func finishOnboarding() {
    Defaults[.GeneralDefSettings].onboardingState = .dismissed
    showsOnboarding = false
  }

  func observeLifecycle() {
    observe(UIApplication.didBecomeActiveNotification) { _, _ in
      RedditCredentialsManager.profile.reloadIfStale()
      if InboxNotifier.shared.isEnabled {
        Task { await InboxNotifier.shared.checkIfStale() }
      }
    }
    observe(UIApplication.didEnterBackgroundNotification) { _, _ in
      InboxNotifier.shared.scheduleRefresh()
      QuickAction.updateShortcutItems(context: PersistenceController.shared.container.viewContext)
    }
    observe(UIScene.didActivateNotification) { app, scene in
      if let window = scene.flatMap(WindowState.state(for:)) {
        app.windowOpened(window)
      }
    }
    observe(UIScene.didDisconnectNotification) { app, scene in
      app.windowClosed(scene.flatMap(WindowState.state(for:)))
    }
  }

  private func observe(_ name: Notification.Name, _ handle: @escaping @MainActor (AppCoordinator, UIScene?) -> Void) {
    NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
      nonisolated(unsafe) let scene = note.object as? UIScene
      MainActor.assumeIsolated {
        if let self {
          handle(self, scene)
        }
      }
    }
  }

  static func needsOnboarding() -> Bool {
    switch Defaults[.GeneralDefSettings].onboardingState {
    case .active: true
    case .unknown: RedditCredentialsManager.shared.credentials.isEmpty
    case .dismissed: false
    }
  }

  func start() {
    guard !started else { return }
    started = true
    ImagePipeline.shared = ImagePipeline(configuration: .withDataCache(name: imageDataCacheName, sizeLimit: 1024 * 1024 * 300), delegate: OriginalImageDataCaching())
    let accounts = RedditCredentialsManager.shared
    showsOnboarding = Self.needsOnboarding()
    selectedAccount = Defaults[.GeneralDefSettings].redditCredentialSelectedID
    if accounts.selectedCredential != nil {
      accounts.updateMe()
    }
    SpotlightSync.shared.observeSubscriptionChanges()
    followSettings()
    Task(priority: .utility) {
      if Nav.opensWebPagesInApp || WebExtensionStore.shared.hasEnabledExtensions {
        await WebExtensionRuntime.shared.start()
      }
    }
    Task(priority: .background) {
      cleanCredentialOrphanEntities()
    }
    #if targetEnvironment(macCatalyst)
      MacUpdater.shared.start()
    #endif
  }

  private func followSettings() {
    Task {
      for await _ in Defaults.updates([.GeneralDefSettings, .indexSubredditsInSpotlight], initial: true) {
        settingsChanged()
      }
    }
    Task {
      for await _ in Observations({ RedditCredentialsManager.shared.validCredentials.map(\.id) }) {
        settingsChanged()
      }
    }
  }

  private func settingsChanged() {
    let account = Defaults[.GeneralDefSettings].redditCredentialSelectedID
    if account != selectedAccount {
      selectedAccount = account
      RedditCredentialsManager.shared.updateMe()
    }
    let owner = SpotlightOwner(account: account, accounts: RedditCredentialsManager.shared.validCredentials.map(\.id), enabled: Defaults[.indexSubredditsInSpotlight])
    if owner != spotlightOwner {
      spotlightOwner = owner
      SpotlightSync.shared.refreshFromStore()
    }
  }
}
