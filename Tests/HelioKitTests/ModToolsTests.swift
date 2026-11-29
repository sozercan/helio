import Foundation
import Testing
@testable import HelioKit

@MainActor
struct ModToolsTests {
  @Test func buildsEachModerationRequest() {
    #expect(RedditAPI.ModAction.approve.path == "approve")
    #expect(RedditAPI.ModAction.remove(spam: true).payload("t3_a")["spam"] == "true")
    #expect(RedditAPI.ModAction.lock(false).path == "unlock")
    #expect(RedditAPI.ModAction.sticky(true).payload("t3_a")["state"] == "true")
    #expect(RedditAPI.ModAction.distinguish(false).payload("t1_a")["how"] == "no")
    #expect(RedditAPI.ModAction.nsfw(true).path == "marknsfw")
    #expect(RedditAPI.ModAction.spoiler(false).path == "unspoiler")
    #expect(RedditAPI.ModAction.approve.payload("t3_a")["id"] == "t3_a")
  }

  @Test func updatesThePostAfterASuccessfulAction() {
    let post = Post(id: "a")
    post.data = PostData.fixture(id: "a")
    ModerationMenuItems.apply(.lock(true), to: .post(post))
    ModerationMenuItems.apply(.sticky(true), to: .post(post))
    ModerationMenuItems.apply(.distinguish(true), to: .post(post))
    ModerationMenuItems.apply(.nsfw(true), to: .post(post))
    ModerationMenuItems.apply(.remove(spam: false), to: .post(post))
    #expect(post.data?.locked == true)
    #expect(post.data?.stickied == true)
    #expect(post.data?.distinguished == "moderator")
    #expect(post.data?.over_18 == true)
    #expect(post.data?.removed_by_category == "moderator")
    ModerationMenuItems.apply(.approve, to: .post(post), moderator: "placeholder")
    #expect(post.data?.removed_by_category == nil)
    #expect(post.data?.approved_by == "placeholder")
    ModerationMenuItems.apply(.remove(spam: false), to: .post(post))
    #expect(post.data?.approved_by == nil)
  }

  @Test func decodesCommentModerationFields() throws {
    let data = try JSONDecoder().decode(CommentData.self, from: Data(#"{"id":"c","can_mod_post":true,"distinguished":"moderator","stickied":false}"#.utf8))
    #expect(data.can_mod_post == true)
    #expect(data.distinguished == "moderator")
  }

  @Test func tracksCommentRemovalAndApproval() {
    var data = CommentData(id: "c")
    data.approved_by = "someone"
    let comment = HelioKit.Comment(data: data)
    ModerationMenuItems.apply(.remove(spam: false), to: .comment(comment))
    #expect(comment.data?.removed == true)
    #expect(comment.data?.approved_by == nil)
    ModerationMenuItems.apply(.approve, to: .comment(comment), moderator: "placeholder")
    #expect(comment.data?.removed == false)
    #expect(comment.data?.approved_by == "placeholder")
  }
}
