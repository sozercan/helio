import Foundation
import LocalAuthentication

class Biometrics {
  static var supportsAppLock: Bool {
    #if os(macOS) || targetEnvironment(macCatalyst)
      false
    #else
      true
    #endif
  }

  let context = LAContext()

  func biometricType() -> String {
    if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) {
      switch context.biometryType {
      case .opticID:
        "Optic ID"
      case .faceID:
        "Face ID"
      case .touchID:
        "Touch ID"
      case .none:
        String(localized: "None")
      @unknown default:
        String(localized: "Unknown")
      }
    } else {
      String(localized: "Passcode")
    }
  }

  static func authenticate() async -> AppLock.Outcome {
    let context = LAContext()
    var error: NSError?
    guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
      return (error as? LAError)?.code == .passcodeNotSet ? .unavailable : .failure
    }
    let authenticated = try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: String(localized: "Identify Yourself!"))
    return authenticated == true ? .success : .failure
  }
}
