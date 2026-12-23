import Foundation

protocol EntityIdentity: Hashable, Sendable {
  var rowID: String { get }
}

struct ThingID: EntityIdentity {
  enum Kind: String, Sendable {
    case comment = "t1"
    case user = "t2"
    case post = "t3"
    case message = "t4"
    case subreddit = "t5"
    case more
  }

  let kind: Kind
  let bareID: String

  init(_ kind: Kind, _ bareID: String) {
    self.kind = kind
    self.bareID = bareID
  }

  init?(fullname: String) {
    guard let separator = fullname.firstIndex(of: "_"), let kind = Kind(rawValue: String(fullname[..<separator])), kind != .more else { return nil }
    let bareID = fullname[fullname.index(after: separator)...]
    guard !bareID.isEmpty else { return nil }
    self.init(kind, String(bareID))
  }

  var fullname: String {
    "\(kind == .more ? Kind.comment.rawValue : kind.rawValue)_\(bareID)"
  }

  var rowID: String {
    switch kind {
    case .comment, .more: bareID + kind.rawValue
    case .user, .post, .message, .subreddit: bareID
    }
  }
}

struct Username: EntityIdentity {
  let name: String
  private let key: String

  init(_ name: String) {
    self.name = name
    self.key = name.lowercased()
  }

  var rowID: String {
    key
  }

  static func == (lhs: Username, rhs: Username) -> Bool {
    lhs.key == rhs.key
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(key)
  }
}

struct MultiPath: EntityIdentity {
  let path: String
  private let key: String

  init(_ path: String) {
    self.path = path
    self.key = RedditAPI.normalizedMultiPath(path)
  }

  var rowID: String {
    key
  }

  static func == (lhs: MultiPath, rhs: MultiPath) -> Bool {
    lhs.key == rhs.key
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(key)
  }
}
