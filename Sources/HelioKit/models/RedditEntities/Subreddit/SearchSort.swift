import Defaults
import Foundation

struct FeedQuery: Hashable, Sendable {
  var text = ""
  var flair: String?

  var isEmpty: Bool {
    text.isEmpty && flair == nil
  }

  var redditQuery: String {
    guard let flair else { return text.isEmpty ? "*" : text }
    let filter = "flair:\"\(flair)\""
    return text.isEmpty ? filter : "\(filter) AND (\(text))"
  }
}

enum SearchSort: Hashable, Defaults.Serializable {
  typealias TimeRange = SubListingSortOption.TopListingSortOption

  case relevance(TimeRange), hot, new, top(TimeRange)

  enum Order: String, CaseIterable {
    case relevance, hot, new, top

    var label: String {
      switch self {
      case .relevance: String(localized: "Relevance")
      case .hot: String(localized: "Hot")
      case .new: String(localized: "New")
      case .top: String(localized: "Top")
      }
    }
  }

  init(_ order: Order, range: TimeRange) {
    self = switch order {
    case .relevance: .relevance(range)
    case .hot: .hot
    case .new: .new
    case .top: .top(range)
    }
  }

  init(closestTo sort: SubListingSortOption) {
    self = switch sort {
    case .best: .relevance(.all)
    case let .controversial(range): .relevance(range)
    case .hot, .rising: .hot
    case .new: .new
    case let .top(range): .top(range)
    }
  }

  var order: Order {
    switch self {
    case .relevance: .relevance
    case .hot: .hot
    case .new: .new
    case .top: .top
    }
  }

  var timeRange: TimeRange? {
    switch self {
    case let .relevance(range), let .top(range): range
    case .hot, .new: nil
    }
  }
}

extension SearchSort: Codable {
  init(from decoder: Decoder) throws {
    try self.init(closestTo: SubListingSortOption(from: decoder))
  }

  func encode(to encoder: Encoder) throws {
    let stored: SubListingSortOption = switch self {
    case .relevance(.all): .best
    case let .relevance(range): .controversial(range)
    case .hot: .hot
    case .new: .new
    case let .top(range): .top(range)
    }
    try stored.encode(to: encoder)
  }
}

extension SearchSort.TimeRange {
  var searchLabel: String {
    switch self {
    case .hour: String(localized: "Past hour")
    case .day: String(localized: "Past day")
    case .week: String(localized: "Past week")
    case .month: String(localized: "Past month")
    case .year: String(localized: "Past year")
    case .all: String(localized: "All time")
    }
  }
}
