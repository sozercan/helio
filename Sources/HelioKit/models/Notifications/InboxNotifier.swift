import BackgroundTasks
import Defaults
import Foundation
import os
import UIKit
import UserNotifications

struct InboxNotificationDefSettings: Equatable, Hashable, Codable, Defaults.Serializable {
  var enabled = false
  var notifiedIDs: [String] = []

  enum CodingKeys: String, CodingKey {
    case enabled, notifiedIDs
  }

  init(enabled: Bool = false, notifiedIDs: [String] = []) {
    self.enabled = enabled
    self.notifiedIDs = notifiedIDs
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
    notifiedIDs = try container.decodeIfPresent([String].self, forKey: .notifiedIDs) ?? []
  }
}

extension Defaults.Keys {
  static let InboxNotificationDefSettings = Key<InboxNotificationDefSettings>("InboxNotificationDefSettings", default: .init())
}

struct InboxNotificationPlan: Equatable {
  struct Item: Equatable {
    let id: String
    let accountID: UUID
    let title: String
    let body: String
  }

  var items: [Item]
  var notifiedIDs: [String]

  static let rememberedLimit = 300

  static func make(unread: [(accountID: UUID, messages: [MessageData])], alreadyNotified: [String], announce: Bool) -> InboxNotificationPlan {
    let seen = Set(alreadyNotified)
    var items: [Item] = []
    var remembered = alreadyNotified
    for (accountID, messages) in unread {
      for message in messages where message.new ?? false {
        guard let id = message.name, !seen.contains(id), !remembered.contains(id) else { continue }
        remembered.append(id)
        if announce {
          items.append(Item(id: id, accountID: accountID, title: title(for: message), body: body(for: message)))
        }
      }
    }
    return InboxNotificationPlan(items: items, notifiedIDs: Array(remembered.suffix(rememberedLimit)))
  }

  static func title(for message: MessageData) -> String {
    let author = message.author.map { "u/\($0)" } ?? message.subreddit_name_prefixed ?? String(localized: "Reddit")
    switch message.type {
    case "post_reply": return String(localized: "\(author) commented on your post")
    case "comment_reply": return String(localized: "\(author) replied to your comment")
    case "username_mention": return String(localized: "\(author) mentioned you")
    default:
      if let subject = message.subject, !subject.isEmpty {
        return String(localized: "\(author): \(subject)")
      }
      return author
    }
  }

  static func body(for message: MessageData) -> String {
    let text = (message.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return text.count > 240 ? String(text.prefix(240)) + "…" : text
  }
}

@MainActor
final class InboxNotifier: NSObject, UNUserNotificationCenterDelegate {
  static let shared = InboxNotifier()
  static let accountKey = "helioInboxAccount"

  private static let logger = Logger(subsystem: "com.sertacozercan.helio", category: "InboxNotifier")
  private var pollTask: Task<Void, Never>?

  static var taskIdentifier: String {
    "\(Bundle.main.bundleIdentifier ?? "com.sertacozercan.helio").inbox-refresh"
  }

  var isEnabled: Bool {
    Defaults[.InboxNotificationDefSettings].enabled
  }

  func start() {
    UNUserNotificationCenter.current().delegate = self
    #if targetEnvironment(macCatalyst)
      startPolling()
    #else
      BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.taskIdentifier, using: nil) { task in
        guard let task = task as? BGAppRefreshTask else {
          task.setTaskCompleted(success: false)
          return
        }
        Task { @MainActor in InboxNotifier.shared.handle(task) }
      }
    #endif
  }

  func setEnabled(_ enabled: Bool) async -> Bool {
    guard enabled else {
      Defaults[.InboxNotificationDefSettings].enabled = false
      pollTask?.cancel()
      pollTask = nil
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskIdentifier)
      try? await UNUserNotificationCenter.current().setBadgeCount(0)
      return false
    }
    let granted = await (try? UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
    guard granted else { return false }
    Defaults[.InboxNotificationDefSettings].enabled = true
    await check(announce: false)
    scheduleRefresh()
    startPolling()
    return true
  }

  func scheduleRefresh() {
    #if !targetEnvironment(macCatalyst)
      guard isEnabled else { return }
      let request = BGAppRefreshTaskRequest(identifier: Self.taskIdentifier)
      request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
      do {
        try BGTaskScheduler.shared.submit(request)
      } catch {
        Self.logger.error("Couldn't schedule inbox refresh: \(error.localizedDescription)")
      }
    #endif
  }

  private func startPolling() {
    #if targetEnvironment(macCatalyst)
      pollTask?.cancel()
      guard isEnabled else { return }
      pollTask = Task { @MainActor [weak self] in
        while !Task.isCancelled {
          try? await Task.sleep(for: .seconds(5 * 60))
          guard let self, !Task.isCancelled, self.isEnabled else { return }
          await self.check(announce: UIApplication.shared.applicationState != .active)
        }
      }
    #endif
  }

  private func handle(_ task: BGAppRefreshTask) {
    scheduleRefresh()
    let work = Task { @MainActor in
      await check(announce: true)
      task.setTaskCompleted(success: !Task.isCancelled)
    }
    task.expirationHandler = { work.cancel() }
  }

  func check(announce: Bool) async {
    guard isEnabled else { return }
    let accounts = RedditCredentialsManager.shared.validCredentials
    var unread: [(accountID: UUID, messages: [MessageData])] = []
    var total = 0
    for account in accounts {
      guard !Task.isCancelled else { return }
      guard let (messages, _) = await RedditAPI.shared.fetchInbox(folder: .unread, limit: 25, markRead: false, altCredential: account), let messages else { continue }
      let fresh = messages.filter { $0.new ?? false }
      total += fresh.count
      unread.append((account.id, fresh))
    }
    let plan = InboxNotificationPlan.make(unread: unread, alreadyNotified: Defaults[.InboxNotificationDefSettings].notifiedIDs, announce: announce)
    Defaults[.InboxNotificationDefSettings].notifiedIDs = plan.notifiedIDs
    for item in plan.items {
      let content = UNMutableNotificationContent()
      content.title = item.title
      content.body = item.body
      content.sound = .default
      content.threadIdentifier = item.accountID.uuidString
      content.userInfo = [Self.accountKey: item.accountID.uuidString]
      let request = UNNotificationRequest(identifier: item.id, content: content, trigger: nil)
      try? await UNUserNotificationCenter.current().add(request)
    }
    try? await UNUserNotificationCenter.current().setBadgeCount(total)
  }

  nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
    let account = (response.notification.request.content.userInfo[Self.accountKey] as? String).flatMap(UUID.init(uuidString:))
    await MainActor.run {
      if let account, RedditCredentialsManager.shared.credentials.contains(where: { $0.id == account }) {
        Defaults[.GeneralDefSettings].redditCredentialSelectedID = account
      }
      Nav.shared.activeTab = .inbox
    }
  }

  nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
    [.banner, .list, .sound]
  }
}
