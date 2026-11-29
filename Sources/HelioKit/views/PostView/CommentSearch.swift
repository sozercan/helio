import Foundation

enum CommentSearch {
  static func matches(roots: [Comment], query: String) -> [String] {
    let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !needle.isEmpty else { return [] }
    var out: [String] = []
    for root in roots {
      appendMatches(root, needle: needle, into: &out)
    }
    return out
  }

  private static func appendMatches(_ comment: Comment, needle: String, into out: inout [String]) {
    guard let data = comment.data, comment.kind != "more" else { return }
    let inBody = data.body?.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    let byAuthor = data.author?.caseInsensitiveCompare(needle) == .orderedSame
    if inBody || byAuthor {
      out.append(comment.id)
    }
    for child in comment.childrenHelio {
      appendMatches(child, needle: needle, into: &out)
    }
  }

  static func collapsedAncestors(of id: String, roots: [Comment]) -> [Comment] {
    var path: [Comment] = []
    for root in roots where findPath(to: id, from: root, path: &path) {
      return path.dropLast().filter { $0.data?.collapsed ?? false }
    }
    return []
  }

  private static func findPath(to id: String, from comment: Comment, path: inout [Comment]) -> Bool {
    path.append(comment)
    if comment.id == id {
      return true
    }
    for child in comment.childrenHelio where findPath(to: id, from: child, path: &path) {
      return true
    }
    path.removeLast()
    return false
  }
}
