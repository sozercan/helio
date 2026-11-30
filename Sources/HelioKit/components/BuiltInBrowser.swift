import SafariServices
import SwiftUI

extension UIApplication {
  var firstKeyWindow: UIWindow? {
    WindowState.current?.window ?? UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive }?.keyWindow
  }
}
