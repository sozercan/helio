import Foundation

enum Score: Hashable {
  case hidden
  case shown(Int)

  init(_ points: Int, isHidden: Bool) {
    self = isHidden ? .hidden : .shown(points)
  }

  var points: Int? {
    if case let .shown(points) = self {
      points
    } else {
      nil
    }
  }

  var text: String? {
    points.map { formatBigNumber($0) }
  }

  var spokenText: String {
    text.map { "\($0) points" } ?? String(localized: "Score hidden")
  }
}
