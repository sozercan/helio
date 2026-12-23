import Foundation
import Testing
@testable import HelioKit

struct InboxNotificationPlanTests {
  private let account = UUID()
  private let other = UUID()

  private func message(_ name: String, type: String = "comment_reply", new: Bool = true, author: String = "someone", subject: String? = nil, body: String = "hello") throws -> MessageData {
    var json: [String: Any] = ["id": name, "name": name, "type": type, "new": new, "author": author, "body": body]
    json["subject"] = subject
    return try JSONDecoder().decode(MessageData.self, from: JSONSerialization.data(withJSONObject: json))
  }

  private func key(_ account: UUID, _ name: String) -> String {
    InboxNotificationPlan.key(accountID: account, fullname: name)
  }

  @Test func announcesOnlyNewUnseenMessagesForBaselinedAccounts() throws {
    let plan = try InboxNotificationPlan.make(
      unread: [(account, [message("t1_a"), message("t1_b", new: false), message("t1_c")])],
      alreadyNotified: [key(account, "t1_c")],
      baselinedAccounts: [account.uuidString],
      announce: true,
    )
    #expect(plan.items.map(\.key) == [key(account, "t1_a")])
    #expect(plan.items.first?.title == "u/someone replied to your comment")
    #expect(plan.silentKeys.isEmpty)
  }

  @Test func firstSuccessfulCheckForAnAccountIsSilent() throws {
    let plan = try InboxNotificationPlan.make(unread: [(account, [message("t4_x", type: "unknown", subject: "Hi")])], alreadyNotified: [], baselinedAccounts: [], announce: true)
    #expect(plan.items.isEmpty)
    #expect(plan.silentKeys == [key(account, "t4_x")])
    #expect(plan.baselinedAccounts == [account.uuidString])
  }

  @Test func notifiesEachAccountForTheSameComment() throws {
    let shared = try message("t1_shared", type: "username_mention")
    let plan = InboxNotificationPlan.make(unread: [(account, [shared]), (other, [shared])], alreadyNotified: [key(account, "t1_shared")], baselinedAccounts: [account.uuidString, other.uuidString], announce: true)
    #expect(plan.items.map(\.key) == [key(other, "t1_shared")])
  }

  @Test func titlesPrivateMessagesWithTheirSubjectAndTrimsLongBodies() throws {
    let long = String(repeating: "a", count: 300)
    let plan = try InboxNotificationPlan.make(unread: [(account, [message("t4_y", type: "unknown", subject: "Lunch?", body: long)])], alreadyNotified: [], baselinedAccounts: [account.uuidString], announce: true)
    #expect(plan.items.first?.title == "u/someone: Lunch?")
    #expect(plan.items.first?.body.count == 241)
  }

  @Test func capsWhatItRemembers() {
    let old = (0 ..< InboxNotificationPlan.rememberedLimit).map { "old\($0)" }
    let remembered = InboxNotificationPlan.remembering(["new", "old5"], in: old)
    #expect(remembered.count == InboxNotificationPlan.rememberedLimit)
    #expect(remembered.last == "new")
    #expect(remembered.first == "old1")
  }

  @Test func keepsSuppressingABacklogLargerThanTheHistory() throws {
    let backlog = try (0 ..< 400).map { try message("t1_m\($0)") }
    var history: [String] = []
    var baselined: [String] = []
    for round in 0 ..< 3 {
      let plan = InboxNotificationPlan.make(unread: [(account, backlog)], alreadyNotified: history, baselinedAccounts: baselined, announce: true)
      if round > 0 {
        #expect(plan.items.isEmpty)
      }
      let current = Set(backlog.map { key(account, $0.name ?? "") })
      history = InboxNotificationPlan.remembering(plan.silentKeys + plan.items.map(\.key), in: history, keeping: current)
      baselined = plan.baselinedAccounts
    }
    #expect(history.count == 400)
  }

  @Test func keepsHistoryForAccountsThatFailedToLoad() {
    let old = (0 ..< 400).map { key(account, "t1_m\($0)") }
    let remembered = InboxNotificationPlan.remembering([], in: old, keeping: [], unknownAccounts: [account])
    #expect(remembered.count == 400)
    #expect(InboxNotificationPlan.remembering([], in: old).count == InboxNotificationPlan.rememberedLimit)
  }

  @Test func treatsAReplacedAccountAsNewEvenWithTheSameID() throws {
    let backlog = try [message("t1_old")]
    let first = InboxNotificationPlan.make(unread: [(account, backlog)], alreadyNotified: [], baselinedAccounts: [], baselineKeys: [account: "user-a"], announce: true)
    #expect(first.items.isEmpty)
    let replaced = try InboxNotificationPlan.make(unread: [(account, [message("t1_other")])], alreadyNotified: first.silentKeys, baselinedAccounts: first.baselinedAccounts, baselineKeys: [account: "user-b"], announce: true)
    #expect(replaced.items.isEmpty)
    #expect(replaced.baselinedAccounts == ["user-a", "user-b"])
  }

  @Test func opensANotificationOnlyForTheSignInItWasFor() throws {
    let original = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant-a")
    var replacement = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant-b")
    replacement = replacement.withID(original.id)
    let digest = try InboxNotificationPlan.baselineKey(for: #require(original.authorizationID))
    #expect(InboxNotifier.credential(for: original.id, authorization: digest, in: [original])?.id == original.id)
    #expect(InboxNotifier.credential(for: original.id, authorization: digest, in: [replacement]) == nil)
    #expect(InboxNotifier.credential(for: original.id, authorization: nil, in: [original]) == nil)
    #expect(InboxNotifier.credential(for: original.id, authorization: digest, in: []) == nil)
  }
}
