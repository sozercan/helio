import Foundation

enum CommentJumpNavigator {
  static func parseSeenCommentIDs(_ seenComments: String?) -> Set<String> {
    guard let seenComments, !seenComments.isEmpty else { return [] }
    return Set(seenComments.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
  }

  static func orderedCommentIDs(roots: [Comment]) -> [String] {
    visibleTargets(roots) { _ in true }
  }

  static func targetIDs(
    roots: [Comment],
    mode: CommentSkipperMode,
    seenComments: String?,
    activeUsername: String?,
  ) -> [String] {
    switch mode {
    case .threads:
      return roots.map(\.id)
    case .originalPoster:
      return visibleTargets(roots) { $0.is_submitter == true }
    case .newComments:
      guard let seenComments else { return [] }
      let seen = parseSeenCommentIDs(seenComments)
      let user = activeUsername?.lowercased()
      return visibleTargets(roots) { data in
        let own = user?.isEmpty == false && data.author?.lowercased() == user
        return !seen.contains(data.id) && !own
      }
    }
  }

  private static func visibleTargets(_ roots: [Comment], matching predicate: (CommentData) -> Bool) -> [String] {
    var results: [String] = []
    func visit(_ comment: Comment) {
      guard let data = comment.data, comment.kind != "more" else { return }
      if predicate(data) {
        results.append(comment.id)
      }
      guard data.collapsed != true else { return }
      for child in comment.childrenHelio {
        visit(child)
      }
    }
    for root in roots {
      visit(root)
    }
    return results
  }

  static func setThreadsCollapsed(_ collapsed: Bool, roots: [Comment]) {
    for root in roots where root.kind != "more" && !root.childrenHelio.isEmpty {
      root.data?.collapsed = collapsed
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
