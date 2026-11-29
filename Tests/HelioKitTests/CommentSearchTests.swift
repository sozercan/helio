import Foundation
import Testing
@testable import HelioKit

@MainActor
struct CommentSearchTests {
  private func comment(_ id: String, body: String, author: String = "someone", collapsed: Bool = false, children: [HelioKit.Comment] = []) -> HelioKit.Comment {
    var data = CommentData(id: id)
    data.body = body
    data.author = author
    data.collapsed = collapsed
    let comment = HelioKit.Comment(data: data)
    comment.childrenHelio = children
    return comment
  }

  @Test func findsMatchesInDisplayOrderIncludingCollapsedReplies() {
    let deep = comment("c3", body: "Swift concurrency is great")
    let roots = [
      comment("c1", body: "I love SWIFT", children: [comment("c2", body: "nothing here", collapsed: true, children: [deep])]),
      comment("c4", body: "unrelated", author: "Swift"),
    ]
    #expect(CommentSearch.matches(roots: roots, query: "swift") == [roots[0].id, deep.id, roots[1].id])
    #expect(CommentSearch.matches(roots: roots, query: "  ").isEmpty)
  }

  @Test func listsCollapsedAncestorsToExpand() {
    let deep = comment("c3", body: "target")
    let middle = comment("c2", body: "middle", collapsed: true, children: [deep])
    let root = comment("c1", body: "root", collapsed: true, children: [middle])
    let other = comment("c4", body: "other")
    #expect(CommentSearch.collapsedAncestors(of: deep.id, roots: [other, root]).map(\.id) == [root.id, middle.id])
    #expect(CommentSearch.collapsedAncestors(of: root.id, roots: [other, root]).isEmpty)
  }
}
