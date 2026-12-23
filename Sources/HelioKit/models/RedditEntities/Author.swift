import Foundation

enum Author: Hashable {
  case deleted
  case user(Username)

  private static let deletedName = "[deleted]"

  init(_ name: String) {
    self = name == Self.deletedName ? .deleted : .user(Username(name))
  }

  var label: String {
    name ?? Self.deletedName
  }

  var name: String? {
    if case let .user(username) = self {
      username.name
    } else {
      nil
    }
  }

  var profile: Router.NavDest? {
    name.map { .reddit(.user(User(name: $0))) }
  }

  func isSameUser(as other: Author?) -> Bool {
    name != nil && self == other
  }
}
