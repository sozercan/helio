import Defaults
import Foundation
import Synchronization

extension SubredditFeedDefSettings {
  static let bridge = Bridge()

  final class Bridge: _DefaultsCodableBridge, Sendable {
    private struct Decoded {
      let stored: String
      let settings: SubredditFeedDefSettings
    }

    private let last = Mutex<Decoded?>(nil)

    func deserialize(_ stored: String?) -> SubredditFeedDefSettings? {
      guard let stored else { return nil }
      if let last = last.withLock({ $0 }), last.stored == stored {
        return last.settings
      }
      guard let settings = try? JSONDecoder().decode(SubredditFeedDefSettings.self, from: Data(stored.utf8)) else { return nil }
      last.withLock { $0 = Decoded(stored: stored, settings: settings) }
      return settings
    }
  }
}
