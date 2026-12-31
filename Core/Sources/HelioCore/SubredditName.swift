import Foundation

package struct SubredditName: Hashable, Sendable, CustomStringConvertible {
  package let name: String
  package let key: String

  package static let profilePrefix = "u_"

  package init(profileOf user: String) {
    self.init(verbatim: Self.profilePrefix + user)
  }

  package init(verbatim name: String) {
    self.name = name
    self.key = name.lowercased()
  }

  package init?(_ raw: String) {
    if !raw.isEmpty, raw.utf8.allSatisfy(Self.isPlainNameByte) {
      self.init(verbatim: raw)
      return
    }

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

  private static func isPlainNameByte(_ byte: UInt8) -> Bool {
    switch byte {
    case UInt8(ascii: "A") ... UInt8(ascii: "Z"),
         UInt8(ascii: "a") ... UInt8(ascii: "z"),
         UInt8(ascii: "0") ... UInt8(ascii: "9"),
         UInt8(ascii: "_"): true
    default: false
    }
  }

  package var description: String {
    name
  }

  package static func == (lhs: SubredditName, rhs: SubredditName) -> Bool {
    lhs.key == rhs.key
  }

  package func hash(into hasher: inout Hasher) {
    hasher.combine(key)
  }
}
