import Defaults
import Foundation

enum CredentialSync {
  private struct LegacyBehavior: Decodable {
    let iCloudSyncCredentials: Bool?
  }

  static var isOn: Bool {
    adoptLegacyChoice()
    return Defaults[.syncsCredentials] ?? true
  }

  static func adoptLegacyChoice(key: Defaults.Key<Bool?> = .syncsCredentials, in defaults: UserDefaults = .standard) {
    guard Defaults[key] == nil else { return }
    let behavior = defaults.string(forKey: Defaults.Keys.BehaviorDefSettings.name)
      .flatMap { try? JSONDecoder().decode(LegacyBehavior.self, from: Data($0.utf8)) }
    Defaults[key] = behavior?.iCloudSyncCredentials ?? true
  }
}
