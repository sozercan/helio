import Foundation

@MainActor
@Observable
final class SelectedAccountProfile {
  enum State { case signedOut, loading, ready, error }

  private(set) var user: User?
  private(set) var state: State = .signedOut
  @ObservationIgnored private var requestID: UUID?
  private(set) var authorizationID: RedditCredential.AuthorizationID?
  @ObservationIgnored private var task: Task<Void, Never>?
  private let currentAccount: @MainActor () -> RedditCredential?
  private let fetch: @MainActor (RedditCredential) async -> UserData?
  private let confirmUser: @MainActor (RedditUser, RedditCredential.AuthorizationID) -> Void

  init(
    currentAccount: @escaping @MainActor () -> RedditCredential? = { RedditCredentialsManager.shared.selectedCredential },
    fetch: @escaping @MainActor (RedditCredential) async -> UserData? = { await RedditAPI.shared.fetchMe(account: $0) },
    confirmUser: @escaping @MainActor (RedditUser, RedditCredential.AuthorizationID) -> Void = { RedditCredentialsManager.shared.confirmUser($0, for: $1) },
  ) {
    self.currentAccount = currentAccount
    self.fetch = fetch
    self.confirmUser = confirmUser
  }

  @ObservationIgnored private var loadedAt: Date?

  var unreadCount: Int {
    max(user?.data?.inbox_count ?? 0, 0)
  }

  var suspensionMessage: String? {
    guard user?.data?.is_suspended == true else { return nil }
    if let expires = user?.data?.suspension_expiration_utc, expires > 0 {
      let date = Date(timeIntervalSince1970: expires)
      if date > Date() {
        let formatted = date.formatted(date: .abbreviated, time: .shortened)
        return "This Reddit account is suspended until \(formatted)."
      }
    }
    return "This Reddit account is suspended."
  }

  func suspensionMessage(for authorization: RedditCredential.AuthorizationID?) -> String? {
    authorization == authorizationID ? suspensionMessage : nil
  }

  enum InboxChange: Equatable, Sendable {
    case readAll
    case delta(Int)

    nonisolated func applied(to count: Int) -> Int {
      switch self {
      case .readAll: 0
      case let .delta(delta): max(0, count + delta)
      }
    }
  }

  private struct TimedInboxChange {
    let change: InboxChange
    let at: Date
  }

  @ObservationIgnored private var inboxChanges: [RedditCredential.AuthorizationID: [TimedInboxChange]] = [:]

  nonisolated static func reconcile(serverCount: Int, with changes: [InboxChange]) -> Int {
    changes.reduce(serverCount) { $1.applied(to: $0) }
  }

  private func record(_ change: InboxChange, for authorization: RedditCredential.AuthorizationID, at now: Date) {
    var changes = inboxChanges[authorization, default: []].filter { now.timeIntervalSince($0.at) < 600 }
    changes.append(TimedInboxChange(change: change, at: now))
    inboxChanges[authorization] = changes
    guard authorization == authorizationID, let count = user?.data?.inbox_count else { return }
    let updated = change.applied(to: count)
    if updated != count {
      user?.data?.inbox_count = updated
    }
  }

  func markInboxRead(for authorization: RedditCredential.AuthorizationID?, at now: Date = Date()) {
    guard let authorization else { return }
    record(.readAll, for: authorization, at: now)
    InboxNotifier.shared.noteInAppRead(.readAll, for: authorization)
  }

  func adjustUnread(by delta: Int, for authorization: RedditCredential.AuthorizationID?, at now: Date = Date()) {
    guard let authorization else { return }
    record(.delta(delta), for: authorization, at: now)
    InboxNotifier.shared.noteInAppRead(.delta(delta), for: authorization)
  }

  func reloadIfStale(olderThan interval: TimeInterval = 5 * 60, now: Date = Date()) {
    if state == .error {
      reload()
      return
    }
    guard let loadedAt, now.timeIntervalSince(loadedAt) >= interval else { return }
    reload()
  }

  @MainActor
  func refresh() async {
    guard !Task.isCancelled else { return }
    await reload()?.value
  }

  @MainActor
  @discardableResult
  func reload() -> Task<Void, Never>? {
    guard let account = currentAccount(), let authorization = account.authorizationID else {
      task?.cancel()
      task = nil
      requestID = nil
      authorizationID = nil
      user = nil
      state = .signedOut
      return nil
    }
    if authorizationID == authorization, let task {
      return task
    }
    task?.cancel()
    if authorizationID != authorization {
      user = nil
    }
    authorizationID = authorization
    state = .loading
    let id = UUID()
    requestID = id
    let task = Task {
      defer {
        if self.requestID == id {
          self.task = nil
          self.requestID = nil
        }
      }
      guard self.requestID == id, !Task.isCancelled else { return }
      let started = Date()
      var data = await self.fetch(account)
      guard self.requestID == id, !Task.isCancelled,
            self.currentAccount()?.authorizationID == authorization else { return }
      if let data, let user = RedditUser(id: data.id, name: data.name) {
        self.confirmUser(user, authorization)
      }
      let pending = self.inboxChanges[authorization, default: []].filter { $0.at >= started }.map(\.change)
      let overlapped = data?.inbox_count != nil && !pending.isEmpty
      if overlapped, let serverCount = data?.inbox_count {
        let previous = self.user?.data?.name == data?.name ? self.user?.data?.inbox_count : nil
        data?.inbox_count = previous ?? Self.reconcile(serverCount: serverCount, with: pending)
      }
      self.user = data.map { User(data: $0) }
      self.loadedAt = data == nil ? self.loadedAt : Date()
      self.state = data == nil ? .error : .ready
      if overlapped {
        Task { @MainActor [weak self] in
          guard let self, self.currentAccount()?.authorizationID == authorization else { return }
          self.reload()
        }
      }
    }
    self.task = task
    return task
  }
}
