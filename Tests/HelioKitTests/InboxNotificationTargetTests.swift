import Defaults
import Foundation
import Testing
@testable import HelioKit

@MainActor
struct InboxNotificationTargetTests {
  private func message(_ fullname: String, type: String = "unknown") throws -> MessageData {
    let json = #"""
    {"id":"abc","name":"\#(fullname)","parent_id":"t1_parent","type":"\#(type)","subreddit":"example","context":"/r/example/comments/p1/title/abc/?context=3","new":true,"body":"Private text"}
    """#
    return try JSONDecoder().decode(MessageData.self, from: Data(json.utf8))
  }

  private func grant(_ suffix: String = "a") throws -> RedditCredential.AuthorizationID {
    try #require(RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant-\(suffix)").authorizationID)
  }

  @Test(arguments: ["username_mention", "post_reply", "comment_reply"])
  func opensExactCommentInTargetWindow(_ type: String) throws {
    let auth = try grant()
    let id = auth.credentialID
    let plan = try InboxNotificationPlan.make(unread: [(id, [message("t1_abc", type: type)])], alreadyNotified: [], baselinedAccounts: [id.uuidString], announce: true)
    let payload = try #require(plan.items.first?.target?.userInfo)
    #expect(payload == ["fullname": "t1_abc", "postID": "p1", "subreddit": "example"])
    let nav = Nav()
    let other = Nav()
    nav[.inbox].onOpen = nil
    nav[.inbox].fullPath = [.reddit(.friends)]
    nav.openInboxNotification(InboxNotificationTarget(userInfo: payload), for: auth)
    #expect(nav.activeTab == .inbox)
    #expect(nav[.inbox].fullPath.count == 1)
    guard case let .reddit(.postHighlighted(post, highlight)) = nav[.inbox].fullPath.first else {
      Issue.record("Expected the exact reply")
      return
    }
    #expect(post.id == "p1")
    #expect(highlight == "t1_abc")
    #expect(other.activeTab == .posts)
    #expect(other[.inbox].fullPath.isEmpty)
  }

  @Test func privateMessageIsConsumedOnceAndOnlyInTheCorrectAccountAndRequest() throws {
    let auth = try grant()
    let messages = try [message("t4_wrong"), message("t4_abc")]
    let payload = try #require(InboxNotificationTarget(message: messages[1])?.userInfo)
    #expect(payload == ["fullname": "t4_abc"])
    let nav = Nav()
    nav.openInboxNotification(InboxNotificationTarget(userInfo: payload), for: auth)
    let firstID = nav.inboxRoute.id
    nav.openInboxNotification(.message("t4_abc"), for: auth)
    var current = nav.inboxRoute
    let currentID = current.id
    #expect(current.takeMessage(from: messages, requestID: firstID, authorization: auth) == nil)
    #expect(current.takeMessage(from: messages, requestID: currentID, authorization: auth)?.name == "t4_abc")
    #expect(current.takeMessage(from: messages, requestID: currentID, authorization: auth) == nil)
    var stale = nav.inboxRoute
    let other = try grant("b")
    #expect(stale.takeMessage(from: messages, requestID: currentID, authorization: other) == nil)
    #expect(stale.message == nil)
    nav.activeTab = .posts
    #expect(nav.inboxRoute.message == nil)
  }

  @Test(arguments: [false, true])
  func notificationSurvivesRestorationAndStaysWithItsWindowAndAccount(switchAccount: Bool) throws {
    let previousSelection = Defaults[.GeneralDefSettings].redditCredentialSelectedID
    let previousWindow = WindowState.current
    let previousMetrics = WindowMetrics.current
    defer {
      Defaults[.GeneralDefSettings].redditCredentialSelectedID = previousSelection
      previousWindow?.activate()
      WindowMetrics.current = previousMetrics
    }

    let first = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant-a")
    let notified = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant-b")
    let manager = RedditCredentialsManager(credentials: [first, notified])
    Defaults[.GeneralDefSettings].redditCredentialSelectedID = first.id
    let auth = try #require(notified.authorizationID)
    let window = WindowState(preparedBeforeWindow: true)
    let other = WindowState()
    window.activate()
    InboxNotifier.openNotification(.message("t4_abc"), account: notified.id, authorization: InboxNotificationPlan.baselineKey(for: auth), in: manager)
    window.open(.subreddit("example"))
    autoSelectCredentialIfNil(manager: manager)
    #expect(manager.selectedCredential?.id == notified.id)
    #expect(window.nav.activeTab == .inbox)
    #expect(window.nav.inboxRoute.authorization == auth)
    let requestID = window.nav.inboxRoute.id

    other.activate()
    if switchAccount {
      Defaults[.GeneralDefSettings].redditCredentialSelectedID = first.id
    }
    let messages = try [message("t4_abc")]
    let result = window.nav.inboxRoute.takeMessage(from: messages, requestID: requestID, authorization: manager.selectedCredential?.authorizationID)
    #expect(result?.name == (switchAccount ? nil : "t4_abc"))
    #expect(window.nav.inboxRoute.message == nil)
    #expect(other.nav.activeTab == .posts)
    #expect(other.nav.inboxRoute.message == nil)
  }

  @Test func failedInboxLoadKeepsThePrivateMessageForRetry() throws {
    let auth = try grant()
    var route = InboxRoute(message: "t4_abc", authorization: auth)
    let requestID = route.id
    #expect(route.takeMessage(from: nil, requestID: requestID, authorization: auth) == nil)
    #expect(route.message == "t4_abc")

    let messages = try [message("t4_other"), message("t4_abc")]
    #expect(route.takeMessage(from: messages, requestID: requestID, authorization: auth)?.name == "t4_abc")
    #expect(route.message == nil)
  }

  @Test func missingDataFallsBackToInbox() throws {
    let nav = Nav()
    let auth = try grant()
    nav.inboxRoute = InboxRoute(folder: .mentions)
    nav[.inbox].fullPath = [.reddit(.friends)]
    nav.openInboxNotification(InboxNotificationTarget(userInfo: [:]), for: auth)
    #expect(nav.activeTab == .inbox)
    #expect(nav[.inbox].fullPath.isEmpty)
    #expect(nav.inboxRoute.folder == .all)
    #expect(nav.inboxRoute.message == nil)
    #expect(InboxNotificationTarget(userInfo: ["fullname": "t1_abc"]) == nil)
    #expect(InboxNotificationTarget(userInfo: ["fullname": "t1_abc", "postID": "p1", "subreddit": "/example"]) == nil)
    var missing = InboxRoute(message: "t4_old", authorization: auth)
    let requestID = missing.id
    #expect(missing.takeMessage(from: [], requestID: requestID, authorization: auth) == nil)
    #expect(missing.message == nil)
  }
}
