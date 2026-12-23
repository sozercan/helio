import Foundation
import LocalAuthentication
import SwiftUI

class Biometrics {
  static var supportsAppLock: Bool {
    #if os(macOS) || targetEnvironment(macCatalyst)
      false
    #else
      true
    #endif
  }

  let context = LAContext()
  var error: NSError?

  func biometricType() -> String {
    if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) {
      switch context.biometryType {
      case .opticID:
        "Optic ID"
      case .faceID:
        "Face ID"
      case .touchID:
        "Touch ID"
      case .none:
        "None"
      @unknown default:
        "Unknown"
      }
    } else {
      "Passcode"
    }
  }

  static func authenticate() async -> AppLock.Outcome {
    let context = LAContext()
    var error: NSError?
    guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
      return (error as? LAError)?.code == .passcodeNotSet ? .unavailable : .failure
    }
    let authenticated = try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Identify Yourself!")
    return authenticated == true ? .success : .failure
  }
}
