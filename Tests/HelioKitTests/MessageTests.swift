import Foundation
import Testing
@testable import HelioKit

struct MessageTests {
  private func decode(_ json: String) throws -> MessageData {
    try JSONDecoder().decode(MessageData.self, from: Data(json.utf8))
  }

  @Test func readsThePostIdFromAPermalink() {
    #expect(getPostId(from: "/r/apple/comments/abc123/a_title/def456/?context=3") == "abc123")
    #expect(getPostId(from: "https://www.reddit.com/r/apple/comments/abc123/") == "abc123")
  }

  @Test func findsTheRouteAfterTheSubreddit() {
    #expect(getPostId(from: "/r/comments/comments/abc123/a_title/") == "abc123")
    #expect(getPostId(from: "https://www.reddit.com/comments/abc123/") == "abc123")
    #expect(getPostId(from: "/comments/r/title/c1/") == "r")
    #expect(getPostId(from: "/r/apple/comments/abc123/r/c1/") == "abc123")
  }

  @Test func rejectsLinksWithoutAPostId() {
    #expect(getPostId(from: "") == nil)
    #expect(getPostId(from: "/r/apple") == nil)
    #expect(getPostId(from: "/r/apple/comments/") == nil)
    #expect(getPostId(from: "/message/messages/xyz") == nil)
  }

  @Test func markAllReadOnlyClearsRowsLoadedBeforeItForTheSameAccount() throws {
    var data = try decode("""
    {"id": "m1", "name": "t4_m1", "author": "someone", "new": true, "created_utc": 100}
    """)
    let mine = try #require(RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant-a").authorizationID)
    let other = try #require(RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant-b").authorizationID)
    let readAll = InboxReadAll(generation: 1, cutoff: 200, issuedAt: Date(timeIntervalSince1970: 1000), authorization: mine)

    data.helioFetchedAt = Date(timeIntervalSince1970: 900)
    #expect(readAll.applies(to: data, currentAuthorization: mine))
    #expect(!readAll.applies(to: data, currentAuthorization: other))

    data.helioFetchedAt = Date(timeIntervalSince1970: 1100)
    #expect(!readAll.applies(to: data, currentAuthorization: mine))

    data.helioFetchedAt = Date(timeIntervalSince1970: 900)
    data.helioReadAllGeneration = 1
    #expect(!readAll.applies(to: data, currentAuthorization: mine))
  }

  @Test func commentRepliesOpenTheirPost() throws {
    let data = try decode("""
    {"id": "r1", "name": "t1_r1", "author": "someone", "subreddit": "apple", "parent_id": "t1_c1",
     "type": "comment_reply", "was_comment": true, "context": "/r/apple/comments/abc123/t/r1/?context=3"}
    """)
    guard case let .reddit(.postHighlighted(post, highlight)) = InboxItem(data).threadInContext else {
      Issue.record("expected a highlighted post")
      return
    }
    #expect(post.id == "abc123")
    #expect(highlight == ThingID(.comment, "c1"))
  }

  @Test func postRepliesHighlightTheReply() throws {
    let data = try decode("""
    {"id": "r2", "name": "t1_r2", "author": "someone", "subreddit": "apple", "parent_id": "t3_abc123",
     "type": "post_reply", "was_comment": true, "context": "/r/apple/comments/abc123/t/r2/?context=3"}
    """)
    guard case let .reddit(.postHighlighted(_, highlight)) = InboxItem(data).threadInContext else {
      Issue.record("expected a highlighted post")
      return
    }
    #expect(highlight == ThingID(.comment, "r2"))
  }

  @Test func aPrivateMessageIsNeverAComment() throws {
    let data = try decode("""
    {"id": "m1", "name": "t4_m1", "subreddit": "apple", "parent_id": null,
     "context": "/r/apple/comments/abc123/t/c9/?context=3"}
    """)
    #expect(InboxItem(data) == .privateMessage(ThingID(.message, "m1")))
    #expect(InboxNotificationTarget(message: data) == .message("t4_m1"))
  }

  @Test func theInboxShowsAReplyInContextAndANotificationShowsTheReply() throws {
    let data = try decode("""
    {"id": "r1", "name": "t1_r1", "subreddit": "apple", "parent_id": "t1_c1",
     "type": "username_mention", "context": "/r/apple/comments/abc123/t/r1/?context=3"}
    """)
    #expect(InboxItem(data) == .comment(ThingID(.comment, "r1"), .mention, in: .init(subreddit: "apple", postID: "abc123", parent: ThingID(.comment, "c1"))))
    #expect(InboxNotificationTarget(message: data) == .comment(subreddit: "apple", postID: "abc123", comment: ThingID(.comment, "r1")))
    guard case let .reddit(.postHighlighted(_, highlight)) = InboxItem(data).threadInContext else {
      Issue.record("expected a highlighted post")
      return
    }
    #expect(highlight == ThingID(.comment, "c1"))
  }

  @Test func privateMessagesHaveNoPost() throws {
    let data = try decode("""
    {"id": "pm1", "name": "t4_pm1", "author": "someone", "subject": "Hi", "body": "Hello",
     "subreddit": null, "parent_id": null, "context": "", "type": "unknown", "was_comment": false}
    """)
    #expect(InboxItem(data).threadInContext == nil)
  }

  @Test func repliesWithAnUnreadableLinkHaveNoPost() throws {
    let data = try decode("""
    {"id": "r3", "name": "t1_r3", "subreddit": "apple", "context": "/r/apple"}
    """)
    #expect(InboxItem(data).threadInContext == nil)
  }
}
