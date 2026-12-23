import Foundation

enum Feed: EntityIdentity {
  case home, forYou, popular, all, saved, discover
  case subreddit(SubredditName)
  case combined(SubredditName)

  static let builtIn: [Feed] = [.home, .forYou, .popular, .all, .saved, .discover]

  static let subredditPrefix = "r/"

  init(named name: SubredditName) {
    self = switch name.key {
    case "popular": .popular
    case "all": .all
    case "mod", "friends": .combined(name)
    case let key where key.contains("+") || key.hasPrefix("all-"): .combined(name)
    default: .subreddit(name)
    }
  }

  init(named name: String) {
    self.init(named: SubredditName(name) ?? SubredditName(verbatim: name))
  }

  init?(key: String) {
    if let feed = Self.builtIn.first(where: { $0.key == key }) {
      self = feed
    } else if key.hasPrefix(Self.subredditPrefix), let name = SubredditName(key) {
      self.init(named: name)
    } else {
      return nil
    }
  }

  var key: String {
    switch self {
    case .home: "home"
    case .forYou: "helioForYou"
    case .popular: "popular"
    case .all: "all"
    case .saved: "helioSaved"
    case .discover: "helioDiscover"
    case let .subreddit(name), let .combined(name): Self.subredditPrefix + name.key
    }
  }

  var rowID: String {
    key
  }

  var name: SubredditName? {
    switch self {
    case let .subreddit(name), let .combined(name): name
    case .home, .forYou, .popular, .all, .saved, .discover: nil
    }
  }

  var community: SubredditName? {
    if case let .subreddit(name) = self {
      name
    } else {
      nil
    }
  }

  var isBuiltIn: Bool {
    name == nil
  }

  var isSorted: Bool {
    self != .forYou && self != .discover
  }

  var isSearchable: Bool {
    isSorted && self != .saved
  }

  func path(userName: String?) -> String? {
    switch self {
    case .home: "/"
    case .popular: "/r/popular/"
    case .all: "/r/all/"
    case .saved: userName.flatMap { $0.isEmpty ? nil : "/user/\($0)/saved/" }
    case let .subreddit(name), let .combined(name): "/r/\(name)/"
    case .forYou, .discover: nil
    }
  }
}

extension Feed: Encodable {
  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(key)
  }
}
