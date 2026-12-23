import SwiftUI
import UIKit

@MainActor
final class WindowState {
  let nav = Nav()
  let commandTargets = CommandTargets()
  let metrics = WindowMetrics()
  let replies = ReplyModalInstance()
  let logOut = LogOutConfirmation()
  let moderation = ModerationFeedback()

  private(set) weak var window: UIWindow?
  private var ignoresFirstRoute: Bool
  private var routeBeforeScene: Route??

  private static var all: [Weak] = []
  private static var latest = Weak()
  private static var pending: WindowState?

  private struct Weak {
    weak var state: WindowState?
  }

  init(preparedBeforeWindow: Bool = false, app: AppCoordinator = .shared) {
    ignoresFirstRoute = preparedBeforeWindow
    Self.all.append(Weak(state: self))
    nav.appSheet = { [weak self] in
      MainActor.assumeIsolated {
        guard let self, app.showsOnboarding, app.isHost(self) else { return nil }
        return .onboarding
      }
    }
  }

  var isOnScreen: Bool {
    switch window?.windowScene?.activationState {
    case .foregroundActive, .foregroundInactive: true
    default: false
    }
  }

  static var windows: [WindowState] {
    all.removeAll { $0.state == nil }
    return all.compactMap(\.state)
  }

  static var current: WindowState? {
    if let current = latest.state {
      return current
    }
    return windows.last { $0.window != nil } ?? windows.last
  }

  static var active: WindowState {
    if let current {
      return current
    }
    let state = WindowState(preparedBeforeWindow: true)
    pending = state
    latest.state = state
    return state
  }

  static func claim() -> WindowState {
    if let state = pending {
      pending = nil
      return state
    }
    return WindowState()
  }

  static func state(for scene: UIScene) -> WindowState? {
    windows.first { $0.window?.windowScene === scene }
  }

  func open(_ route: Route?) {
    guard nav.sceneID != nil else {
      routeBeforeScene = route
      return
    }
    let ignored = ignoresFirstRoute
    ignoresFirstRoute = false
    if let route, !ignored {
      nav.open(route)
    }
  }

  func connect(sceneID: String) {
    if nav.attach(sceneID: sceneID) {
      ignoresFirstRoute = true
    }
    if let route = routeBeforeScene {
      routeBeforeScene = nil
      open(route)
    }
  }

  func performPendingQuickAction() {
    guard let session = window?.windowScene?.session.persistentIdentifier, let action = pendingQuickActions.removeValue(forKey: session) else { return }
    AppLock.shared.whenUnlocked { [nav] in action.perform(on: nav) }
  }

  func activate() {
    Self.latest.state = self
    WindowMetrics.current = metrics
  }

  fileprivate func attach(to window: UIWindow?) {
    guard self.window !== window else { return }
    self.window = window
    nav.window = window
    commandTargets.window = window
    if let window {
      if let session = window.windowScene?.session {
        connect(sceneID: session.persistentIdentifier)
      }
      if window.isKeyWindow || Self.latest.state?.window == nil {
        activate()
      }
      if !(window.gestureRecognizers ?? []).contains(where: { $0 is ActivatingTouchRecognizer }) {
        window.addGestureRecognizer(ActivatingTouchRecognizer())
      }
      if window.windowScene?.activationState == .foregroundActive {
        performPendingQuickAction()
      }
    }
  }
}

private final class ActivatingTouchRecognizer: UIGestureRecognizer {
  init() {
    super.init(target: nil, action: nil)
    cancelsTouchesInView = false
    delaysTouchesBegan = false
    delaysTouchesEnded = false
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
    if let window = view as? UIWindow, let scene = window.windowScene {
      WindowState.state(for: scene)?.activate()
    }
    state = .failed
  }

  override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool {
    false
  }

  override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool {
    false
  }
}

private struct WindowStateAttacher: UIViewRepresentable {
  let state: WindowState

  func makeUIView(context: Context) -> AttachingView {
    let view = AttachingView()
    view.state = state
    view.isUserInteractionEnabled = false
    return view
  }

  func updateUIView(_ uiView: AttachingView, context: Context) {}

  final class AttachingView: UIView {
    weak var state: WindowState?
    private var keyObserver: NSObjectProtocol?

    override func didMoveToWindow() {
      super.didMoveToWindow()
      state?.attach(to: window)
      if let keyObserver {
        NotificationCenter.default.removeObserver(keyObserver)
      }
      keyObserver = nil
      guard let window else { return }
      keyObserver = NotificationCenter.default.addObserver(forName: UIWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.state?.activate() }
      }
    }

    deinit {
      if let keyObserver {
        NotificationCenter.default.removeObserver(keyObserver)
      }
    }
  }
}

private struct NavKey: EnvironmentKey {
  static var defaultValue: Nav {
    MainActor.assumeIsolated { WindowState.active.nav }
  }
}

private struct CommandTargetsKey: EnvironmentKey {
  static var defaultValue: CommandTargets {
    MainActor.assumeIsolated { WindowState.active.commandTargets }
  }
}

private struct ReplyModalKey: EnvironmentKey {
  static var defaultValue: ReplyModalInstance {
    MainActor.assumeIsolated { WindowState.active.replies }
  }
}

private struct LogOutConfirmationKey: EnvironmentKey {
  static var defaultValue: LogOutConfirmation {
    MainActor.assumeIsolated { WindowState.active.logOut }
  }
}

private struct ModerationFeedbackKey: EnvironmentKey {
  static var defaultValue: ModerationFeedback {
    MainActor.assumeIsolated { WindowState.active.moderation }
  }
}

private struct WindowMetricsKey: EnvironmentKey {
  static var defaultValue: WindowMetrics {
    .current
  }
}

extension EnvironmentValues {
  var nav: Nav {
    get { self[NavKey.self] }
    set { self[NavKey.self] = newValue }
  }

  var commandTargets: CommandTargets {
    get { self[CommandTargetsKey.self] }
    set { self[CommandTargetsKey.self] = newValue }
  }

  var windowMetrics: WindowMetrics {
    get { self[WindowMetricsKey.self] }
    set { self[WindowMetricsKey.self] = newValue }
  }

  var replyModal: ReplyModalInstance {
    get { self[ReplyModalKey.self] }
    set { self[ReplyModalKey.self] = newValue }
  }

  var logOutConfirmation: LogOutConfirmation {
    get { self[LogOutConfirmationKey.self] }
    set { self[LogOutConfirmationKey.self] = newValue }
  }

  var moderationFeedback: ModerationFeedback {
    get { self[ModerationFeedbackKey.self] }
    set { self[ModerationFeedbackKey.self] = newValue }
  }
}

private struct WindowStateFocusedValueKey: FocusedValueKey {
  typealias Value = WindowState
}

extension FocusedValues {
  var windowState: WindowState? {
    get { self[WindowStateFocusedValueKey.self] }
    set { self[WindowStateFocusedValueKey.self] = newValue }
  }
}

extension View {
  func windowState(_ state: WindowState) -> some View {
    environment(\.nav, state.nav)
      .environment(\.commandTargets, state.commandTargets)
      .environment(\.windowMetrics, state.metrics)
      .environment(\.replyModal, state.replies)
      .environment(\.logOutConfirmation, state.logOut)
      .environment(\.moderationFeedback, state.moderation)
      .focusedSceneValue(\.windowState, state)
      .background(WindowStateAttacher(state: state))
  }
}

extension Nav {
  func open(_ route: Route) {
    if activeTab != .posts {
      activeTab = .posts
    }
    if let subreddit = route.post?.subreddit {
      self[.posts].showFeedRoot(NavEntry(.feed(Feed(named: subreddit))), then: NavEntry(route))
    } else {
      self[.posts].showFeedRoot(NavEntry(route))
    }
  }
}

struct OpenInNewWindowButton: View {
  let route: Route?
  @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    if supportsMultipleWindows, let route {
      Button("Open in New Window", systemImage: "macwindow.badge.plus") {
        openWindow(value: route)
      }
    }
  }
}
