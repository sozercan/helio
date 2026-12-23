import Foundation
import Testing
@testable import HelioKit

@MainActor
struct CommentSearchTests {
  private func comment(_ id: String, body: String, author: String = "someone", collapsed: Bool = false, children: [HelioKit.Comment] = []) -> HelioKit.Comment {
    var data = CommentData(id: id)
    data.body = RedditMarkdown(body)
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

  @Test func expandsTheMatchAndEveryCollapsedCommentAboveIt() {
    let deep = comment("c3", body: "target", collapsed: true)
    let middle = comment("c2", body: "middle", children: [deep])
    let root = comment("c1", body: "root", collapsed: true, children: [middle])
    let other = comment("c4", body: "other")
    #expect(CommentSearch.collapsedComments(revealing: deep.id, roots: [other, root]).map(\.id) == [root.id, deep.id])
    #expect(CommentSearch.collapsedComments(revealing: root.id, roots: [other, root]).map(\.id) == [root.id])
    #expect(CommentSearch.collapsedComments(revealing: other.id, roots: [other, root]).isEmpty)
  }

  @Test func contentVersionChangesWhenRepliesLoadOrBodiesChange() {
    let reply = comment("c2", body: "first")
    let root = comment("c1", body: "root", children: [reply])
    let before = CommentSearch.contentVersion(roots: [root])
    reply.childrenHelio = [comment("c3", body: "loaded later")]
    let afterLoad = CommentSearch.contentVersion(roots: [root])
    #expect(afterLoad != before)
    reply.data?.body = "other"
    let afterEdit = CommentSearch.contentVersion(roots: [root])
    #expect(afterEdit != afterLoad)
    reply.data?.author = "another"
    #expect(CommentSearch.contentVersion(roots: [root]) != afterEdit)
  }
}
