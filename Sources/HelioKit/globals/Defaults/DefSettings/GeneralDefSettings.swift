import Defaults
import Foundation

struct GeneralDefSettings: Equatable, Hashable, Codable, Defaults.Serializable {
  enum OnboardingState: String, Codable {
    case unknown, dismissed, active
  }

  var redditCredentialSelectedID: UUID? = nil
  var onboardingState: OnboardingState = .unknown
  var useAuth: Bool = false
}
