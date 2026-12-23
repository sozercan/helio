import Foundation
import Testing
@testable import HelioKit

struct SwipeActionTests {
  @Test func legacySlotsUseTheCurrentStyleAndRejectForeignActions() throws {
    let json = #"""
    {
      "id": "post-swipe-actions",
      "leftFirst": {"base": {"id": "save-post-swipe-action", "label": "Old label"}},
      "leftSecond": {"base": {"id": "delete-comment-swipe-action"}},
      "rightFirst": {"base": {"id": "unknown"}},
      "rightSecond": {"base": {"id": "none"}}
    }
    """#
    let set = try JSONDecoder().decode(SwipeActionsSet<PostSwipe>.self, from: Data(json.utf8))
    #expect(set == SwipeActionsSet<PostSwipe>(id: "post-swipe-actions", leftFirst: .save))
    #expect(set.leftFirst.command.style.label == "Save")
  }

  @Test func savedSlotsCanStillBeReadByEarlierVersions() throws {
    struct Saved: Decodable {
      struct Base: Decodable {
        let id, label: String
        let icon, color, bgColor: [String: String]
      }

      let base: Base
    }
    let encoded = try JSONEncoder().encode(CommentSwipe.save)
    let saved = try JSONDecoder().decode(Saved.self, from: encoded).base
    #expect(saved.id == "save-comment-swipe-action")
    #expect(saved.label == "Save")
    #expect(saved.icon["active"] == "bookmark.slash.fill")
    #expect(saved.color["normal"] == "FFFFFF")
    #expect(saved.bgColor["normal"] == "2FD058")
    #expect(try JSONDecoder().decode(CommentSwipe.self, from: encoded) == .save)
  }

  @Test func menusUseTheFillOnlyWhenTheActionHasItsOwn() {
    #expect(SwipeStyle.save.menuColor == "2FD058")
    #expect(SwipeStyle.reply.menuColor == "0B84FE")
    #expect(SwipeStyle.reply.bgColor.normal == "353439")
  }

  @Test @MainActor func longSwipesRespectThresholdsAndPermissions() {
    let comment = Comment(data: CommentData(id: "test"))
    let actions = SwipeActionsSet<CommentSwipe>(id: "test", leftFirst: .save, leftSecond: .delete, rightSecond: .reply)
    func trigger(_ x: CGFloat) -> SwipeTrigger<CommentSwipe> {
      SwipeUI<CommentSwipe>.triggeredAction(for: x, actionsSet: actions, entity: comment)
    }
    #expect(trigger(-74) == .idle)
    #expect(trigger(-75) == .first(.save))
    #expect(trigger(-150) == .first(.save))
    #expect(trigger(149) == .idle)
    #expect(trigger(150) == .second(.reply))
    #expect(SwipeUI<CommentSwipe>.triggeredAction(for: 150, actionsSet: actions, entity: nil) == .idle)
  }

  @Test @MainActor func repliesAndEditsStayInTheirOwnWindowAndAccount() async throws {
    let account = try #require(ScreenAccount(RedditCredential(apiAppID: "placeholder-app-id", refreshToken: "placeholder-refresh-token")))
    let first = ReplyModalInstance()
    let second = ReplyModalInstance()
    let post = Post(id: "test")
    let comment = Comment(data: getCommentSampleData(false))
    await PostSwipe.reply.command.run(post, SwipeContext(account: account, replies: first))
    await CommentSwipe.reply.command.run(comment, SwipeContext(account: account, replies: second))
    #expect(first.subject == .init(target: .post(post), account: account))
    #expect(second.subject == .init(target: .comment(comment), account: account))
    first.subject = nil
    await CommentSwipe.edit.command.run(comment, SwipeContext(account: account, replies: second))
    #expect(first.subject == nil)
    #expect(second.subject == .init(target: .commentEdit(comment), account: account))
  }
}
