import Foundation

enum CommentSearch {
  struct Entry: Sendable {
    let id: String
    let body: String
    let author: String
  }

  static func snapshot(of thread: CommentThread) -> [Entry] {
    thread.comments.map { Entry(id: $0.id, body: $0.data?.body.source ?? "", author: $0.data?.author ?? "") }
  }

  static func matches(in entries: [Entry], query: String) -> [String] {
    let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !needle.isEmpty else { return [] }
    let asciiNeedle = needle.utf8Span.isKnownASCII ? needle.lowercased() : nil
    return entries.filter { entry in
      let bodyMatches = if let asciiNeedle, entry.body.utf8Span.isKnownASCII {
        entry.body.lowercased().range(of: asciiNeedle, options: .literal) != nil
      } else {
        entry.body.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
      }
      return bodyMatches || entry.author.caseInsensitiveCompare(needle) == .orderedSame
    }.map(\.id)
  }

  static func matches(in thread: CommentThread, query: String) -> [String] {
    matches(in: snapshot(of: thread), query: query)
  }

  static func contentVersion(of thread: CommentThread) -> Int {
    var hasher = Hasher()
    for comment in thread.comments {
      hasher.combine(comment.id)
      hasher.combine(comment.data?.body)
      hasher.combine(comment.data?.author)
    }
    return hasher.finalize()
  }

  @MainActor
  static func collapsedComments(revealing id: String, in thread: CommentThread) -> [Comment] {
    thread.path(to: id).filter(\.isCollapsed)
  }
}
