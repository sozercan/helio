import Foundation
import Testing
@testable import HelioKit

struct InboxNotificationPlanTests {
  private let account = UUID()

  private func message(_ name: String, type: String = "comment_reply", new: Bool = true, author: String = "someone", subject: String? = nil, body: String = "hello") throws -> MessageData {
    var json: [String: Any] = ["id": name, "name": name, "type": type, "new": new, "author": author, "body": body]
    json["subject"] = subject
    return try JSONDecoder().decode(MessageData.self, from: JSONSerialization.data(withJSONObject: json))
  }

  @Test func announcesOnlyNewUnseenMessages() throws {
    let plan = try InboxNotificationPlan.make(
      unread: [(account, [message("t1_a"), message("t1_b", new: false), message("t1_c")])],
      alreadyNotified: ["t1_c"],
      announce: true,
    )
    #expect(plan.items.map(\.id) == ["t1_a"])
    #expect(plan.items.first?.title == "u/someone replied to your comment")
    #expect(plan.notifiedIDs == ["t1_c", "t1_a"])
  }

  @Test func remembersWithoutAnnouncingWhenTurnedOn() throws {
    let plan = try InboxNotificationPlan.make(unread: [(account, [message("t4_x", type: "unknown", subject: "Hi")])], alreadyNotified: [], announce: false)
    #expect(plan.items.isEmpty)
    #expect(plan.notifiedIDs == ["t4_x"])
  }

  @Test func titlesPrivateMessagesWithTheirSubjectAndTrimsLongBodies() throws {
    let long = String(repeating: "a", count: 300)
    let plan = try InboxNotificationPlan.make(unread: [(account, [message("t4_y", type: "unknown", subject: "Lunch?", body: long)])], alreadyNotified: [], announce: true)
    #expect(plan.items.first?.title == "u/someone: Lunch?")
    #expect(plan.items.first?.body.count == 241)
  }

  @Test func capsWhatItRemembers() throws {
    let old = (0 ..< InboxNotificationPlan.rememberedLimit).map { "t1_old\($0)" }
    let plan = try InboxNotificationPlan.make(unread: [(account, [message("t1_new")])], alreadyNotified: old, announce: true)
    #expect(plan.notifiedIDs.count == InboxNotificationPlan.rememberedLimit)
    #expect(plan.notifiedIDs.last == "t1_new")
    #expect(plan.notifiedIDs.first == "t1_old1")
  }
}
