import Defaults

enum PostLayout: String, Codable, CaseIterable, Identifiable {
  case large
  case compact
  case canvas

  var id: String {
    rawValue
  }

  var title: String {
    switch self {
    case .large: "Large Posts"
    case .compact: "Compact Posts"
    case .canvas: "Canvas"
    }
  }

  var systemImage: String {
    switch self {
    case .large: "rectangle.expand.vertical"
    case .compact: "rectangle.compress.vertical"
    case .canvas: "square.grid.2x2"
    }
  }

  static func available(for feed: Feed) -> [PostLayout] {
    switch feed {
    case .saved: [.large, .compact]
    case .discover: []
    default: allCases
    }
  }
}

enum PostLayoutScope: Hashable, Sendable {
  case feed(Feed)
  case standard

  var feed: Feed? {
    if case let .feed(feed) = self {
      feed
    } else {
      nil
    }
  }
}

extension SubredditFeedDefSettings {
  func layout(for scope: PostLayoutScope, compactByDefault: Bool) -> PostLayout {
    if case let .feed(feed) = scope, let saved = layouts[feed], PostLayout.available(for: feed).contains(saved) {
      return saved
    }
    return compactByDefault ? .compact : .large
  }
}
