#if targetEnvironment(macCatalyst)
  import Foundation
  import HelioMacUpdaterInterface
  import Observation
  import os

  @MainActor
  @Observable
  final class MacUpdater {
    static let shared = MacUpdater()

    private static let logger = Logger(subsystem: "com.sertacozercan.helio", category: "Updater")
    @ObservationIgnored private let updater: (any HelioMacUpdating)?
    private var checksAutomatically = false
    private(set) var canCheckForUpdates = false

    var isAvailable: Bool {
      updater != nil
    }

    var automaticallyChecks: Bool {
      get { checksAutomatically }
      set {
        updater?.automaticallyChecksForUpdates = newValue
        refresh()
      }
    }

    private init() {
      updater = Self.loadUpdater()
      guard let updater else { return }
      refresh()
      updater.observeCanCheckForUpdates { [weak self] canCheck in
        Task { @MainActor in self?.canCheckForUpdates = canCheck }
      }
      NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.refresh() }
      }
    }

    private func refresh() {
      let value = updater?.automaticallyChecksForUpdates ?? false
      if value != checksAutomatically {
        checksAutomatically = value
      }
    }

    func start() {
      if updater?.start() == false {
        Self.logger.error("The updater didn't start")
      }
    }

    func checkForUpdates() {
      updater?.checkForUpdates()
    }

    private static func loadUpdater() -> (any HelioMacUpdating)? {
      guard let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String, !key.isEmpty else {
        logger.info("No SUPublicEDKey in Info.plist; updates are off")
        return nil
      }
      guard let url = Bundle.main.builtInPlugInsURL?.appendingPathComponent("HelioMacUpdater.bundle"),
            let bundle = Bundle(url: url)
      else {
        logger.error("No updater plugin in the app")
        return nil
      }
      do {
        try bundle.loadAndReturnError()
      } catch {
        logger.error("Couldn't load the updater plugin: \(error.localizedDescription, privacy: .public)")
        return nil
      }
      guard let updater = (bundle.principalClass as? NSObject.Type)?.init() as? any HelioMacUpdating else {
        logger.error("The updater plugin's principal class isn't an updater")
        return nil
      }
      return updater
    }
  }
#endif
