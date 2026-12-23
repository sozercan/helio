import BackgroundTasks
import CryptoKit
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

extension InboxNotificationDefSettings {
  mutating func merge(_ others: [RedditCredential], into account: RedditCredential) {
    guard let authorization = account.authorizationID else { return }
    let baselineKey = InboxNotificationPlan.baselineKey(for: authorization)
    for other in others {
      let key = other.authorizationID.map(InboxNotificationPlan.baselineKey)
      if let index = baselinedAccounts.firstIndex(where: { $0 == key }) {
        baselinedAccounts.remove(at: index)
        if !baselinedAccounts.contains(baselineKey) {
          baselinedAccounts.append(baselineKey)
        }
      }
      let prefix = "\(other.id.uuidString):"
      guard notifiedIDs.contains(where: { $0.hasPrefix(prefix) }) else { continue }
      var seen = Set<String>()
      notifiedIDs = notifiedIDs.map { key in
        key.hasPrefix(prefix) ? InboxNotificationPlan.key(accountID: account.id, fullname: String(key.dropFirst(prefix.count))) : key
      }.filter { seen.insert($0).inserted }
    }
  }

  mutating func forget(_ account: RedditCredential) {
    notifiedIDs.removeAll { $0.hasPrefix("\(account.id.uuidString):") }
    if let authorization = account.authorizationID {
      baselinedAccounts.removeAll { $0 == InboxNotificationPlan.baselineKey(for: authorization) }
    }
  }
}

struct InboxBadge {
  struct Inbox {
    var signIns: Set<RedditCredential.AuthorizationID>
    var unread: Int
  }

  private(set) var inboxes: [Inbox] = []

  var total: Int {
    inboxes.reduce(0) { $0 + $1.unread }
  }

  mutating func add(_ signIns: [RedditCredential], unread: Int) {
    inboxes.append(Inbox(signIns: Set(signIns.compactMap(\.authorizationID)), unread: unread))
  }

  mutating func apply(_ change: SelectedAccountProfile.InboxChange, for authorization: RedditCredential.AuthorizationID) -> Bool {
    guard let index = inboxes.firstIndex(where: { $0.signIns.contains(authorization) }) else { return false }
    let updated = change.applied(to: inboxes[index].unread)
    guard updated != inboxes[index].unread else { return false }
    inboxes[index].unread = updated
    return true
  }

  mutating func forget(_ accountID: UUID) {
    for index in inboxes.indices {
      inboxes[index].signIns = inboxes[index].signIns.filter { $0.credentialID != accountID }
    }
    inboxes.removeAll(where: \.signIns.isEmpty)
  }
}

struct InboxNotificationPlan: Equatable {
  struct Item: Equatable {
    let key: String
    let accountID: UUID
    let title: String
    let body: String
    let target: InboxNotificationTarget?
  }

  var items: [Item]
  var silentKeys: [String]
  var baselinedAccounts: [String]

  static let rememberedLimit = 300

  static func key(accountID: UUID, fullname: String) -> String {
    "\(accountID.uuidString):\(fullname)"
  }

  static func baselineKey(for authorization: RedditCredential.AuthorizationID) -> String {
    var hasher = SHA256()
    hasher.update(data: Data(authorization.credentialID.uuidString.utf8))
    hasher.update(data: authorization.grantID)
    return hasher.finalize().prefix(16).map { String(format: "%02x", $0) }.joined()
  }

  static func signInsByUser(_ accounts: [RedditCredential], preferring selectedID: UUID?) -> [[RedditCredential]] {
    var users: [[RedditCredential]] = []
    for account in accounts {
      if let index = users.firstIndex(where: { $0.contains { $0.isSameUser(as: account) } }) {
        users[index].insert(account, at: account.id == selectedID ? 0 : users[index].endIndex)
      } else {
        users.append([account])
      }
    }
    return users
  }

  static func make(unread: [(accountID: UUID, messages: [MessageData])], alreadyNotified: [String], baselinedAccounts: [String], baselineKeys: [UUID: String] = [:], announce: Bool) -> InboxNotificationPlan {
    let seen = Set(alreadyNotified)
    var baselined = baselinedAccounts
    var items: [Item] = []
    var silent: [String] = []
    var planned = Set<String>()
    for (accountID, messages) in unread {
      let baselineKey = baselineKeys[accountID] ?? accountID.uuidString
      let isBaselined = baselined.contains(baselineKey)
      for message in messages where message.new ?? false {
        guard let fullname = message.name else { continue }
        let key = key(accountID: accountID, fullname: fullname)
        guard !seen.contains(key), planned.insert(key).inserted else { continue }
        if announce, isBaselined {
          items.append(Item(key: key, accountID: accountID, title: title(for: message), body: body(for: message), target: InboxNotificationTarget(message: message)))
        } else {
          silent.append(key)
        }
      }
      if !isBaselined {
        baselined.append(baselineKey)
      }
    }
    return InboxNotificationPlan(items: items, silentKeys: silent, baselinedAccounts: baselined)
  }

  static func remembering(_ keys: [String], in history: [String], keeping current: Set<String> = [], unknownAccounts: Set<UUID> = []) -> [String] {
    var updated = history
    for key in keys where !updated.contains(key) {
      updated.append(key)
    }
    let unknownPrefixes = unknownAccounts.map { "\($0.uuidString):" }
    func pinned(_ key: String) -> Bool {
      current.contains(key) || unknownPrefixes.contains { key.hasPrefix($0) }
    }
    let older = Set(updated.filter { !pinned($0) }.suffix(rememberedLimit))
    return updated.filter { pinned($0) || older.contains($0) }
  }

  static func title(for message: MessageData) -> String {
    let author = message.author.map { "u/\($0)" } ?? message.subreddit_name_prefixed ?? String(localized: "Reddit")
    switch InboxItem(message) {
    case .comment(_, .postReply, _): return String(localized: "\(author) commented on your post")
    case .comment(_, .commentReply, _): return String(localized: "\(author) replied to your comment")
    case .comment(_, .mention, _): return String(localized: "\(author) mentioned you")
    case .comment, .privateMessage:
      if let subject = message.subject, !subject.isEmpty {
        return String(localized: "\(author): \(subject)")
      }
      return author
    }
  }

  static func body(for message: MessageData) -> String {
    let text = (message.body ?? "").excerpt.trimmingCharacters(in: .whitespacesAndNewlines)
    return text.count > 240 ? String(text.prefix(240)) + "…" : text
  }
}

@MainActor
final class InboxNotifier: NSObject, UNUserNotificationCenterDelegate {
  static let shared = InboxNotifier()
  static let accountKey = "helioInboxAccount"
  static let authorizationKey = "helioInboxAuthorization"

  private static let logger = Logger(subsystem: "com.sertacozercan.helio", category: "InboxNotifier")
  private var pollTask: Task<Void, Never>?
  private var generation = 0
  private var badge = InboxBadge()
  private var inAppReads = 0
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
      badge = InboxBadge()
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
    var completed = false
    let complete: @MainActor (Bool) -> Void = { success in
      guard !completed else { return }
      completed = true
      task.setTaskCompleted(success: success)
    }
    let work = Task { @MainActor in
      await check(announce: true)
      complete(!Task.isCancelled)
    }
    task.expirationHandler = {
      Task { @MainActor in
        work.cancel()
        InboxNotifier.shared.cancelChecks()
        complete(false)
      }
    }
  }

  func cancelChecks() {
    checks.cancel()
  }

  private func isCurrent(_ generation: Int) -> Bool {
    generation == self.generation && isEnabled && !Task.isCancelled
  }

  private func fetchUnread(_ account: RedditCredential, generation: Int) async -> [MessageData]? {
    var messages: [MessageData] = []
    var after = ""
    for _ in 0 ..< Self.maxPages {
      guard isCurrent(generation), isSignedIn(account), case let .success(page) = await RedditAPI.shared.fetchInbox(folder: .unread, after: after, limit: Self.pageLimit, markRead: false, account: account), page.skipped == 0 else { return nil }
      messages += page.items
      guard let next = page.after, !next.isEmpty, !page.items.isEmpty else { break }
      after = next
    }
    return messages
  }

  private func fetchUnread(anyOf signIns: [RedditCredential], generation: Int) async -> (account: RedditCredential, messages: [MessageData])? {
    for account in signIns {
      if let messages = await fetchUnread(account, generation: generation), isSignedIn(account) {
        return (account, messages)
      }
    }
    return nil
  }

  private func isSignedIn(_ account: RedditCredential) -> Bool {
    guard let authorization = account.authorizationID else { return false }
    return RedditCredentialsManager.shared.containsAuthorization(authorization)
  }

  private lazy var checks = InboxCheckRunner { [weak self] announce in
    await self?.performCheck(announce: announce) ?? false
  }

  func checkIfStale() async {
    await checks.checkIfStale()
  }

  func check(announce: Bool) async {
    await checks.check(announce: announce)
  }

  private func performCheck(announce: Bool) async -> Bool {
    let generation = generation
    let reads = inAppReads
    guard isCurrent(generation) else { return false }
    var unread: [(accountID: UUID, messages: [MessageData])] = []
    var loadedAccounts: [RedditCredential] = []
    var badge = InboxBadge()
    var merged: [(account: RedditCredential, others: [RedditCredential])] = []
    var everyAccountLoaded = true
    var unknownAccounts: Set<UUID> = []
    for signIns in InboxNotificationPlan.signInsByUser(RedditCredentialsManager.shared.validCredentials, preferring: Defaults[.GeneralDefSettings].redditCredentialSelectedID) {
      let loaded = await fetchUnread(anyOf: signIns, generation: generation)
      guard isCurrent(generation) else { return false }
      guard let (account, messages) = loaded else {
        everyAccountLoaded = false
        unknownAccounts.formUnion(signIns.map(\.id))
        continue
      }
      let fresh = messages.filter { $0.new ?? false }
      badge.add(signIns, unread: fresh.count)
      unread.append((account.id, fresh))
      loadedAccounts.append(account)
      merged.append((account, signIns.filter { $0.id != account.id }))
    }
    guard isCurrent(generation) else { return false }
    let current = Set(unread.flatMap { account in account.messages.compactMap { $0.name.map { InboxNotificationPlan.key(accountID: account.accountID, fullname: $0) } } })
    var settings = Defaults[.InboxNotificationDefSettings]
    for (account, others) in merged {
      settings.merge(others, into: account)
    }
    let baselineKeys = Dictionary(loadedAccounts.compactMap { account in account.authorizationID.map { (account.id, InboxNotificationPlan.baselineKey(for: $0)) } }, uniquingKeysWith: { first, _ in first })
    let plan = InboxNotificationPlan.make(unread: unread, alreadyNotified: settings.notifiedIDs, baselinedAccounts: settings.baselinedAccounts, baselineKeys: baselineKeys, announce: announce)
    Defaults[.InboxNotificationDefSettings].notifiedIDs = InboxNotificationPlan.remembering(plan.silentKeys, in: settings.notifiedIDs, keeping: current, unknownAccounts: unknownAccounts)
    Defaults[.InboxNotificationDefSettings].baselinedAccounts = plan.baselinedAccounts
    for item in plan.items {
      guard isCurrent(generation), let account = loadedAccounts.first(where: { $0.id == item.accountID }), isSignedIn(account) else { continue }
      let content = UNMutableNotificationContent()
      content.title = item.title
      content.body = item.body
      content.sound = .default
      content.threadIdentifier = item.accountID.uuidString
      var userInfo = item.target?.userInfo ?? [:]
      userInfo[Self.accountKey] = item.accountID.uuidString
      if let authorization = account.authorizationID {
        userInfo[Self.authorizationKey] = InboxNotificationPlan.baselineKey(for: authorization)
      }
      content.userInfo = userInfo
      do {
        try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: item.key, content: content, trigger: nil))
        guard isSignedIn(account) else {
          UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [item.key])
          continue
        }
        let history = Defaults[.InboxNotificationDefSettings].notifiedIDs
        Defaults[.InboxNotificationDefSettings].notifiedIDs = InboxNotificationPlan.remembering([item.key], in: history, keeping: current, unknownAccounts: unknownAccounts)
      } catch {
        Self.logger.error("Couldn't schedule an inbox notification: \(error.localizedDescription)")
      }
    }
    guard everyAccountLoaded, isCurrent(generation) else { return false }
    guard reads == inAppReads else {
      checks.requeue()
      return false
    }
    if loadedAccounts.allSatisfy(isSignedIn) {
      self.badge = badge
      try? await UNUserNotificationCenter.current().setBadgeCount(badge.total)
    }
    return true
  }

  func noteInAppRead(_ change: SelectedAccountProfile.InboxChange, for authorization: RedditCredential.AuthorizationID) {
    inAppReads += 1
    guard isEnabled, badge.apply(change, for: authorization) else { return }
    showBadge()
  }

  func forget(_ account: RedditCredential) {
    let notified = Defaults[.InboxNotificationDefSettings].notifiedIDs.filter { $0.hasPrefix("\(account.id.uuidString):") }
    Defaults[.InboxNotificationDefSettings].forget(account)
    if !notified.isEmpty {
      UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: notified)
    }
    badge.forget(account.id)
    if isEnabled {
      showBadge()
    }
  }

  private func showBadge() {
    let total = badge.total
    Task { try? await UNUserNotificationCenter.current().setBadgeCount(total) }
  }

  nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
    let userInfo = response.notification.request.content.userInfo
    let target = InboxNotificationTarget(userInfo: userInfo)
    let account = (userInfo[Self.accountKey] as? String).flatMap(UUID.init(uuidString:))
    let authorization = userInfo[Self.authorizationKey] as? String
    await MainActor.run {
      AppLock.shared.whenUnlocked { Self.openNotification(target, account: account, authorization: authorization, in: .shared) }
    }
  }

  static func openNotification(_ target: InboxNotificationTarget?, account: UUID?, authorization: String?, in manager: RedditCredentialsManager) {
    guard let match = credential(for: account, authorization: authorization, in: manager.validCredentials), let grant = match.authorizationID else { return }
    Defaults[.GeneralDefSettings].redditCredentialSelectedID = match.id
    WindowState.active.nav.openInboxNotification(target, for: grant)
  }

  nonisolated static func credential(for account: UUID?, authorization: String?, in credentials: [RedditCredential]) -> RedditCredential? {
    guard let account, let authorization else { return nil }
    return credentials.first { credential in
      credential.id == account && credential.authorizationID.map { InboxNotificationPlan.baselineKey(for: $0) } == authorization
    }
  }

  nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
    let active = await MainActor.run { UIApplication.shared.applicationState == .active }
    return active ? [.list] : [.banner, .list, .sound]
  }
}

@MainActor
@Observable
final class InboxRefreshSignal {
  static let shared = InboxRefreshSignal()

  private(set) var generation = 0

  func request() {
    generation += 1
  }
}
