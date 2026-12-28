import Testing
@testable import HelioKit

@MainActor
struct CommentThreadStorageTests {
  @Test func threadKeepsMarkdownAndReplyPathsWithoutRawListingsOrHTML() async {
    let root = ThingID(.comment, "root")
    let more = MoreComments(id: "m", parent_id: root.fullname, depth: 1, count: 1, children: ["reply"])
    let thread = CommentThread([.comment("root", replies: [.more(more)])])
    var leaf = CommentData(id: "leaf", body: "**text**", body_html: "<strong>text</strong>")
    leaf.replies = .first("")
    let added = await thread.replace(more, asked: 1, with: [
      .comment("reply", parent: root, replies: [.comment(leaf)]),
    ], account: nil)

    #expect(added.map(\.fullname) == ["t1_reply", "t1_leaf"])
    #expect(thread.path(to: leaf.identity.rowID).map(\.identity) == [root, ThingID(.comment, "reply"), leaf.identity])
    #expect(thread.comment("leaf").data?.body == leaf.body)
    #expect(thread.comments.allSatisfy { $0.data?.replies == nil && $0.data?.body_html == nil })
  }
}
