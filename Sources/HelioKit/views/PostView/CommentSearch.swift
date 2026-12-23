import Foundation

enum CommentSearch {
  struct Entry: Sendable {
    let id: String
    let body: String
    let author: String
  }

  static func snapshot(roots: [Comment]) -> [Entry] {
    var out: [Entry] = []
    for root in roots {
      appendEntries(root, into: &out)
    }
    return out
  }

  private static func appendEntries(_ comment: Comment, into out: inout [Entry]) {
    guard let data = comment.data, comment.kind != "more" else { return }
    out.append(Entry(id: comment.id, body: data.body?.source ?? "", author: data.author ?? ""))
    for child in comment.childrenHelio {
      appendEntries(child, into: &out)
    }
  }

  static func matches(in entries: [Entry], query: String) -> [String] {
    let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !needle.isEmpty else { return [] }
    return entries.filter { entry in
      entry.body.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        || entry.author.caseInsensitiveCompare(needle) == .orderedSame
    }.map(\.id)
  }

  static func matches(roots: [Comment], query: String) -> [String] {
    matches(in: snapshot(roots: roots), query: query)
  }

  static func contentVersion(roots: [Comment]) -> Int {
    var hasher = Hasher()
    for root in roots {
      combineContent(root, into: &hasher)
    }
    return hasher.finalize()
  }

  private static func combineContent(_ comment: Comment, into hasher: inout Hasher) {
    hasher.combine(comment.id)
    hasher.combine(comment.kind)
    hasher.combine(comment.data?.body)
    hasher.combine(comment.data?.author)
    for child in comment.childrenHelio {
      combineContent(child, into: &hasher)
    }
  }

  static func collapsedComments(revealing id: String, roots: [Comment]) -> [Comment] {
    var path: [Comment] = []
    for root in roots where findPath(to: id, from: root, path: &path) {
      return path.filter { $0.data?.collapsed ?? false }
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
