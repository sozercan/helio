import Foundation
import Testing
@testable import HelioKit

@MainActor
struct CommentSearchTests {
  @Test func findsMatchesInDisplayOrderIncludingCollapsedReplies() {
    let thread = CommentThread([
      .comment("c1", body: "I love SWIFT", replies: [.comment("c2", body: "nothing here", collapsed: true, replies: [.comment("c3", body: "Swift concurrency is great")])]),
      .comment("c4", body: "unrelated", author: "Swift"),
    ])
    #expect(CommentSearch.matches(in: CommentSearch.snapshot(of: thread), query: "swift") == ["c1t1", "c3t1", "c4t1"])
    #expect(CommentSearch.matches(in: CommentSearch.snapshot(of: thread), query: "  ").isEmpty)
  }

  @Test func ignoresAccentsInBodiesButRequiresAnExactCaseInsensitiveAuthor() {
    let entries: [CommentSearch.Entry] = [
      .init(id: "ascii", body: "Try the CAFE nearby", author: ""),
      .init(id: "composed", body: "Café ☕", author: ""),
      .init(id: "decomposed", body: "cafe\u{301}", author: ""),
      .init(id: "author", body: "", author: "Cafe"),
      .init(id: "partial", body: "", author: "CafeFan"),
    ]
    #expect(CommentSearch.matches(in: entries, query: "  cAfE\n") == ["ascii", "composed", "decomposed", "author"])
    #expect(CommentSearch.matches(in: entries, query: "CAFÉ") == ["ascii", "composed", "decomposed"])
  }

  @Test func expandsTheMatchAndEveryCollapsedCommentAboveIt() {
    let thread = CommentThread([
      .comment("c4", body: "other"),
      .comment("c1", body: "root", collapsed: true, replies: [.comment("c2", body: "middle", replies: [.comment("c3", body: "target", collapsed: true)])]),
    ])
    #expect(CommentSearch.collapsedComments(revealing: "c3t1", in: thread).map(\.id) == ["c1t1", "c3t1"])
    #expect(CommentSearch.collapsedComments(revealing: "c1t1", in: thread).map(\.id) == ["c1t1"])
    #expect(CommentSearch.collapsedComments(revealing: "c4t1", in: thread).isEmpty)
  }

  @Test func contentVersionChangesWhenRepliesLoadOrBodiesChange() {
    let thread = CommentThread([.comment("c1", body: "root", replies: [.comment("c2", body: "first")])])
    let reply = thread.comment("c2")
    let before = CommentSearch.contentVersion(of: thread)
    thread.insert(HelioKit.Comment(data: CommentData(id: "c3")), under: reply.identity)
    let afterLoad = CommentSearch.contentVersion(of: thread)
    #expect(afterLoad != before)
    reply.data?.body = "other"
    let afterEdit = CommentSearch.contentVersion(of: thread)
    #expect(afterEdit != afterLoad)
    reply.data?.author = "another"
    #expect(CommentSearch.contentVersion(of: thread) != afterEdit)
  }
}
