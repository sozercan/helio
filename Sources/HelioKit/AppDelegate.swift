import AVFoundation
import CoreHaptics
import Foundation
import UIKit

public class AppDelegate: UIResponder, UIApplicationDelegate {
  private(set) static var instance: AppDelegate!
  var supportsHaptics: Bool = false

  public func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
    AppDelegate.instance = self
    _ = WindowMetrics.current
    setAudioToMixWithOthers()

    let hapticCapability = CHHapticEngine.capabilitiesForHardware()
    supportsHaptics = hapticCapability.supportsHaptics
    InboxNotifier.shared.start()
    AppLockCover.shared.start()
    AppCoordinator.shared.observeLifecycle()
    LaunchFeedPrefetch.shared.observeLaunch()
    ConnectionWatch.shared.start()

    return true
  }

  public func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
    if let shortcutItem = options.shortcutItem {
      pendingQuickActions[connectingSceneSession.persistentIdentifier] = QuickAction(shortcutItem)
    }

    LaunchFeedPrefetch.shared.sceneConnects(opensLaunchFeed: !application.supportsMultipleScenes && !options.opensSomethingElse)

    let sceneConfiguration = UISceneConfiguration(name: "Custom Configuration", sessionRole: connectingSceneSession.role)
    sceneConfiguration.delegateClass = CustomSceneDelegate.self

    return sceneConfiguration
  }

  public func application(_ application: UIApplication, didDiscardSceneSessions sceneSessions: Set<UISceneSession>) {
    ReadingSessionStore.clear(windows: sceneSessions.map(\.persistentIdentifier))
  }
}

class CustomSceneDelegate: UIResponder, UIWindowSceneDelegate {
  func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
    guard let action = QuickAction(shortcutItem) else {
      completionHandler(false)
      return
    }
    AppLock.shared.whenUnlocked { action.perform(on: (WindowState.state(for: windowScene) ?? WindowState.active).nav) }
    completionHandler(true)
  }
}

private let audioSessionQueue = DispatchQueue(label: "audio-session", qos: .userInitiated)

func scheduleAudioMixing(_ mix: Bool) {
  audioSessionQueue.async { setAudioToMixWithOthers(mix) }
}

public func setAudioToMixWithOthers(_ mix: Bool = true) {
  let session = AVAudioSession.sharedInstance()
  do {
    if mix {
      try session.setCategory(.playback, options: .mixWithOthers)
      try? session.setActive(false, options: .notifyOthersOnDeactivation)
    } else {
      try session.setCategory(.playback)
      try session.setActive(true)
    }
  } catch {
    print("Error setting audio session: \(error)")
  }
}
