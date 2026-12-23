import Foundation

@MainActor
enum CommentJumpNavigator {
  static func parseSeenCommentIDs(_ seenComments: String?) -> Set<String> {
    guard let seenComments, !seenComments.isEmpty else { return [] }
    return Set(seenComments.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
  }

  static func orderedCommentIDs(in thread: CommentThread) -> [String] {
    visibleTargets(in: thread) { _ in true }
  }

  static func targetIDs(
    in thread: CommentThread,
    mode: CommentSkipperMode,
    seenComments: String?,
    activeUsername: String?,
  ) -> [String] {
    switch mode {
    case .threads:
      return thread.roots.map(\.id)
    case .originalPoster:
      return visibleTargets(in: thread) { $0.is_submitter == true }
    case .newComments:
      guard let seenComments else { return [] }
      let seen = parseSeenCommentIDs(seenComments)
      let user = activeUsername?.lowercased()
      return visibleTargets(in: thread) { data in
        let own = user?.isEmpty == false && data.author.lowercased() == user
        return !seen.contains(data.id) && !own
      }
    }
  }

  private static func visibleTargets(in thread: CommentThread, matching predicate: (CommentData) -> Bool) -> [String] {
    var results: [String] = []
    thread.visit { comment in
      if let data = comment.data, predicate(data) {
        results.append(comment.id)
      }
      return !comment.isCollapsed
    }
    return results
  }

  static func setThreadsCollapsed(_ collapsed: Bool, in thread: CommentThread) {
    for root in thread.roots.compactMap(\.comment) where !thread.replies(to: root).isEmpty {
      root.helioData?.userCollapse = collapsed
    }
  }

  static func step(
    targets: [String],
    orderedIDs: [String] = [],
    currentID: String?,
    direction: Int,
  ) -> String? {
    guard !targets.isEmpty, direction != 0 else { return nil }
    if let currentID, let index = targets.firstIndex(of: currentID) {
      let nextIndex = (index + (direction > 0 ? 1 : -1) + targets.count) % targets.count
      return targets[nextIndex]
    }
    if let currentID, !orderedIDs.isEmpty, let currentPos = orderedIDs.firstIndex(of: currentID) {
      let positions = Dictionary(uniqueKeysWithValues: orderedIDs.enumerated().map { ($0.element, $0.offset) })
      if direction > 0 {
        if let next = targets.first(where: { (positions[$0] ?? -1) > currentPos }) {
          return next
        }
        return targets.first
      } else {
        if let prev = targets.last(where: { (positions[$0] ?? Int.max) < currentPos }) {
          return prev
        }
        return targets.last
      }
    }
    return direction > 0 ? targets.first : targets.last
  }
}
