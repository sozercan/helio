import UIKit

@MainActor
enum BackSwipe {
  static var inProgress: Bool {
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
    return windows.contains { window in
      window.rootViewController.map(isPopping) ?? false
    }
  }

  static func isActive(_ recognizer: UIGestureRecognizer?) -> Bool {
    guard let recognizer, recognizer.isEnabled else { return false }
    return recognizer.state == .began || recognizer.state == .changed
  }

  private static func isPopping(_ controller: UIViewController) -> Bool {
    if let nav = controller as? UINavigationController,
       isActive(nav.interactivePopGestureRecognizer) || isActive(nav.interactiveContentPopGestureRecognizer)
    {
      return true
    }
    if controller.children.contains(where: isPopping) {
      return true
    }
    return controller.presentedViewController.map(isPopping) ?? false
  }
}
