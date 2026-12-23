import Foundation

struct SubredditName: Hashable, Sendable, CustomStringConvertible {
  let name: String
  let key: String

  static let profilePrefix = "u_"

  init(profileOf user: String) {
    self.init(verbatim: Self.profilePrefix + user)
  }

  init(verbatim name: String) {
    self.name = name
    self.key = name.lowercased()
  }

  init?(_ raw: String) {
    var parts = raw.trimmingCharacters(in: .whitespacesAndNewlines)[...]
    if let scheme = parts.range(of: "://") {
      parts = parts[scheme.upperBound...].drop { $0 != "/" }
    }
    while parts.first == "/" {
      parts.removeFirst()
    }
    if parts.lowercased().hasPrefix("r/") {
      parts.removeFirst(2)
    }
    parts = parts.prefix { $0 != "/" && $0 != "?" && $0 != "#" }
    guard !parts.isEmpty else { return nil }
    self.init(verbatim: String(parts))
  }

  var description: String {
    name
  }

  static func == (lhs: SubredditName, rhs: SubredditName) -> Bool {
    lhs.key == rhs.key
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(key)
  }
}
