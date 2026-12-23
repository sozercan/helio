import Foundation

enum Author: Hashable {
  case deleted
  case user(String)

  private static let deletedName = "[deleted]"

  init(_ name: String) {
    self = name == Self.deletedName ? .deleted : .user(name)
  }

  var label: String {
    name ?? Self.deletedName
  }

  var name: String? {
    if case let .user(name) = self {
      name
    } else {
      nil
    }
  }

  var profile: Router.NavDest? {
    name.map { .reddit(.user(User(id: $0))) }
  }

  func isSameUser(as other: Author?) -> Bool {
    name != nil && self == other
  }
}
