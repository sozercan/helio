import Defaults
import SwiftUI
import UIKit

@MainActor
@Observable
final class AppLock {
  enum State { case locked, authenticating, unlocked }
  enum Outcome { case success, failure, unavailable }

  static let shared = AppLock(
    isEnabled: { Biometrics.supportsAppLock && Defaults[.GeneralDefSettings].useAuth },
    authenticate: Biometrics.authenticate,
  )

  private(set) var state: State {
    didSet { onChange() }
  }

  @ObservationIgnored var onChange: @MainActor () -> Void = {}
  @ObservationIgnored private let isEnabled: @MainActor () -> Bool
  @ObservationIgnored private let authenticate: @MainActor () async -> Outcome
  @ObservationIgnored private var asksOnReturn = true
  @ObservationIgnored private var attempt = 0
  @ObservationIgnored private var waiting: [@MainActor () -> Void] = []

  init(isEnabled: @escaping @MainActor () -> Bool, authenticate: @escaping @MainActor () async -> Outcome) {
    self.isEnabled = isEnabled
    self.authenticate = authenticate
    state = isEnabled() ? .locked : .unlocked
  }

  func covers(activeScene: Bool) -> Bool {
    isEnabled() && !(state == .unlocked && activeScene)
  }

  func whenUnlocked(_ action: @escaping @MainActor () -> Void) {
    if state == .unlocked {
      action()
    } else {
      waiting.append(action)
    }
  }

  func appBecameActive() {
    guard isEnabled() else {
      unlock()
      return
    }
    if state == .locked, asksOnReturn {
      ask()
    }
  }

  func appResignedActive() {
    guard isEnabled(), state != .authenticating else { return }
    lock()
  }

  func appEnteredBackground() {
    guard isEnabled() else { return }
    lock()
  }

  func retry() {
    guard state == .locked else { return }
    ask()
  }

  private func lock() {
    attempt += 1
    asksOnReturn = true
    if state != .locked {
      state = .locked
    }
  }

  private func ask() {
    attempt += 1
    let current = attempt
    state = .authenticating
    Task {
      let outcome = await authenticate()
      guard current == attempt else { return }
      switch outcome {
      case .success, .unavailable: unlock()
      case .failure:
        asksOnReturn = false
        state = .locked
      }
    }
  }

  private func unlock() {
    if state != .unlocked {
      state = .unlocked
    }
    let actions = waiting
    waiting = []
    actions.forEach { $0() }
  }
}

@MainActor
final class AppLockCover {
  static let shared = AppLockCover(lock: .shared)

  private final class CoverWindow: UIWindow {
    weak var previousKey: UIWindow?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
      super.hitTest(point, with: event) ?? rootViewController?.view
    }
  }

  private let lock: AppLock
  private var windows: [ObjectIdentifier: CoverWindow] = [:]

  init(lock: AppLock) {
    self.lock = lock
  }

  func start() {
    lock.onChange = { [weak self] in self?.updateAll() }
    observe(UIApplication.didBecomeActiveNotification) { cover, _ in cover.lock.appBecameActive() }
    observe(UIApplication.willResignActiveNotification) { cover, _ in cover.lock.appResignedActive() }
    observe(UIApplication.didEnterBackgroundNotification) { cover, _ in cover.lock.appEnteredBackground() }
    observe(UIScene.willConnectNotification) { $0.update($1, active: true) }
    observe(UIScene.didActivateNotification) { $0.update($1, active: true) }
    observe(UIScene.willDeactivateNotification) { $0.update($1, active: false) }
    observe(UIScene.didDisconnectNotification) { cover, scene in
      if let scene {
        cover.windows[ObjectIdentifier(scene)] = nil
      }
    }
  }

  private func observe(_ name: Notification.Name, _ handle: @escaping @MainActor (AppLockCover, UIWindowScene?) -> Void) {
    NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
      nonisolated(unsafe) let scene = note.object as? UIWindowScene
      MainActor.assumeIsolated {
        if let self {
          handle(self, scene)
        }
      }
    }
  }

  private func updateAll() {
    for scene in UIApplication.shared.connectedScenes {
      update(scene as? UIWindowScene, active: scene.activationState == .foregroundActive)
    }
  }

  private func update(_ scene: UIWindowScene?, active: Bool) {
    guard let scene, scene.session.role == .windowApplication else { return }
    let id = ObjectIdentifier(scene)
    if lock.covers(activeScene: active) {
      let window = windows[id] ?? makeWindow(in: scene)
      windows[id] = window
      if !window.isKeyWindow {
        window.previousKey = scene.keyWindow ?? window.previousKey
        window.makeKeyAndVisible()
      }
      hideFromAccessibility(true, in: scene)
    } else if let window = windows.removeValue(forKey: id) {
      let next = window.previousKey ?? scene.windows.first { $0 !== window && !$0.isHidden }
      window.isHidden = true
      hideFromAccessibility(false, in: scene)
      next?.makeKey()
    }
  }

  private func hideFromAccessibility(_ hidden: Bool, in scene: UIWindowScene) {
    for window in scene.windows where !(window is CoverWindow) {
      window.accessibilityElementsHidden = hidden
    }
  }

  private func makeWindow(in scene: UIWindowScene) -> CoverWindow {
    let window = CoverWindow(windowScene: scene)
    window.windowLevel = .alert + 1
    window.accessibilityViewIsModal = true
    window.rootViewController = UIHostingController(rootView: AppLockScreen(lock: lock))
    return window
  }
}

private struct AppLockScreen: View {
  let lock: AppLock
  @Default(.AppearanceDefSettings) private var appearance

  var body: some View {
    VStack(spacing: 24) {
      AppMark(size: 112)
        .accessibilityHidden(true)
      if lock.state != .unlocked {
        Text("Helio is locked")
          .font(.title2.bold())
        Button("Unlock") { lock.retry() }
          .buttonStyle(.borderedProminent)
          .controlSize(.large)
          .disabled(lock.state == .authenticating)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color(uiColor: .systemBackground), ignoresSafeAreaEdges: .all)
    .tint(InMemoryTheme.shared.currentTheme.general.accentColor())
    .preferredColorScheme(appearance.colorScheme.colorScheme)
  }
}

extension View {
  func onOpenURLWhenUnlocked(perform action: @escaping @MainActor (URL) -> Void) -> some View {
    onOpenURL { url in
      AppLock.shared.whenUnlocked { action(url) }
    }
  }
}
