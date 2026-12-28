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
