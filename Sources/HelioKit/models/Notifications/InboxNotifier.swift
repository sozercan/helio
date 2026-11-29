import BackgroundTasks
import Defaults
import Foundation
import os
import UIKit
import UserNotifications

struct InboxNotificationDefSettings: Equatable, Hashable, Codable, Defaults.Serializable {
  var enabled = false
  var notifiedIDs: [String] = []
  var baselinedAccounts: [String] = []

  enum CodingKeys: String, CodingKey {
    case enabled, notifiedIDs, baselinedAccounts
  }

  init(enabled: Bool = false, notifiedIDs: [String] = [], baselinedAccounts: [String] = []) {
    self.enabled = enabled
    self.notifiedIDs = notifiedIDs
    self.baselinedAccounts = baselinedAccounts
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
    notifiedIDs = try container.decodeIfPresent([String].self, forKey: .notifiedIDs) ?? []
    baselinedAccounts = try container.decodeIfPresent([String].self, forKey: .baselinedAccounts) ?? []
  }
}

extension Defaults.Keys {
  static let InboxNotificationDefSettings = Key<InboxNotificationDefSettings>("InboxNotificationDefSettings", default: .init())
}

struct InboxNotificationPlan: Equatable {
  struct Item: Equatable {
    let key: String
    let accountID: UUID
    let title: String
    let body: String
  }

  var items: [Item]
  var silentKeys: [String]
  var baselinedAccounts: [String]

  static let rememberedLimit = 300

  static func key(accountID: UUID, fullname: String) -> String {
    "\(accountID.uuidString):\(fullname)"
  }

  static func make(unread: [(accountID: UUID, messages: [MessageData])], alreadyNotified: [String], baselinedAccounts: [String], announce: Bool) -> InboxNotificationPlan {
    let seen = Set(alreadyNotified)
    var baselined = baselinedAccounts
    var items: [Item] = []
    var silent: [String] = []
    var planned = Set<String>()
    for (accountID, messages) in unread {
      let isBaselined = baselined.contains(accountID.uuidString)
      for message in messages where message.new ?? false {
        guard let fullname = message.name else { continue }
        let key = key(accountID: accountID, fullname: fullname)
        guard !seen.contains(key), planned.insert(key).inserted else { continue }
        if announce, isBaselined {
          items.append(Item(key: key, accountID: accountID, title: title(for: message), body: body(for: message)))
        } else {
          silent.append(key)
        }
      }
      if !isBaselined {
        baselined.append(accountID.uuidString)
      }
    }
    return InboxNotificationPlan(items: items, silentKeys: silent, baselinedAccounts: baselined)
  }

  static func remembering(_ keys: [String], in history: [String]) -> [String] {
    var updated = history
    for key in keys where !updated.contains(key) {
      updated.append(key)
    }
    return Array(updated.suffix(rememberedLimit))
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
  private var generation = 0
  static let pageLimit = 100
  static let maxPages = 5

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
    generation += 1
    guard enabled else {
      Defaults[.InboxNotificationDefSettings].enabled = false
      Defaults[.InboxNotificationDefSettings].baselinedAccounts = []
      pollTask?.cancel()
      pollTask = nil
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskIdentifier)
      try? await UNUserNotificationCenter.current().setBadgeCount(0)
      return false
    }
    let granted = await (try? UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
    guard granted else { return false }
    Defaults[.InboxNotificationDefSettings].baselinedAccounts = []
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

  private func isCurrent(_ generation: Int) -> Bool {
    generation == self.generation && isEnabled && !Task.isCancelled
  }

  private func fetchUnread(_ account: RedditCredential) async -> [MessageData]? {
    var messages: [MessageData] = []
    var after = ""
    for _ in 0 ..< Self.maxPages {
      guard let (page, next) = await RedditAPI.shared.fetchInbox(folder: .unread, after: after, limit: Self.pageLimit, markRead: false, altCredential: account), let page else { return nil }
      messages += page
      guard let next, !next.isEmpty, !page.isEmpty else { break }
      after = next
    }
    return messages
  }

  func check(announce: Bool) async {
    let generation = generation
    guard isCurrent(generation) else { return }
    var unread: [(accountID: UUID, messages: [MessageData])] = []
    var total = 0
    var everyAccountLoaded = true
    for account in RedditCredentialsManager.shared.validCredentials {
      guard isCurrent(generation) else { return }
      guard let messages = await fetchUnread(account) else {
        everyAccountLoaded = false
        continue
      }
      let fresh = messages.filter { $0.new ?? false }
      total += fresh.count
      unread.append((account.id, fresh))
    }
    guard isCurrent(generation) else { return }
    let settings = Defaults[.InboxNotificationDefSettings]
    let plan = InboxNotificationPlan.make(unread: unread, alreadyNotified: settings.notifiedIDs, baselinedAccounts: settings.baselinedAccounts, announce: announce)
    Defaults[.InboxNotificationDefSettings].notifiedIDs = InboxNotificationPlan.remembering(plan.silentKeys, in: settings.notifiedIDs)
    Defaults[.InboxNotificationDefSettings].baselinedAccounts = plan.baselinedAccounts
    for item in plan.items {
      guard isCurrent(generation) else { return }
      let content = UNMutableNotificationContent()
      content.title = item.title
      content.body = item.body
      content.sound = .default
      content.threadIdentifier = item.accountID.uuidString
      content.userInfo = [Self.accountKey: item.accountID.uuidString]
      do {
        try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: item.key, content: content, trigger: nil))
        let history = Defaults[.InboxNotificationDefSettings].notifiedIDs
        Defaults[.InboxNotificationDefSettings].notifiedIDs = InboxNotificationPlan.remembering([item.key], in: history)
      } catch {
        Self.logger.error("Couldn't schedule an inbox notification: \(error.localizedDescription)")
      }
    }
    guard everyAccountLoaded, isCurrent(generation) else { return }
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
