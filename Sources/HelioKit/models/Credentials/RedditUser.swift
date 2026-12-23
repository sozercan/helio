import Defaults
import Foundation

struct RedditUser: Codable, Defaults.Serializable, Hashable, Sendable {
  var id: String?
  let name: String

  init?(id: String? = nil, name: String?) {
    guard let name, !name.isEmpty else { return nil }
    self.id = id
    self.name = name
  }

  func isSame(as other: RedditUser) -> Bool {
    if let id, let otherID = other.id {
      return id == otherID
    }
    return isNamed(other.name)
  }

  func isNamed(_ name: String?) -> Bool {
    name?.caseInsensitiveCompare(self.name) == .orderedSame
  }
}
