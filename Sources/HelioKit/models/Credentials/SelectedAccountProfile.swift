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
  private let persistUserName: @MainActor (String, RedditCredential.AuthorizationID) -> Void

  init(
    currentAccount: @escaping @MainActor () -> RedditCredential? = { RedditCredentialsManager.shared.selectedCredential },
    fetch: @escaping @MainActor (RedditCredential) async -> UserData? = { await RedditAPI.shared.fetchMe(altCredential: $0) },
    persistUserName: @escaping @MainActor (String, RedditCredential.AuthorizationID) -> Void = { RedditCredentialsManager.shared.backfillUserName($0, for: $1) },
  ) {
    self.currentAccount = currentAccount
    self.fetch = fetch
    self.persistUserName = persistUserName
  }

  @ObservationIgnored private var loadedAt: Date?

  var unreadCount: Int {
    max(user?.data?.inbox_count ?? 0, 0)
  }

  private struct LocalInboxCount {
    let count: Int
    let at: Date
  }

  @ObservationIgnored private var localInboxCounts: [RedditCredential.AuthorizationID: LocalInboxCount] = [:]

  func markInboxRead(for authorization: RedditCredential.AuthorizationID?, at now: Date = Date()) {
    guard let authorization else { return }
    localInboxCounts[authorization] = LocalInboxCount(count: 0, at: now)
    guard authorization == authorizationID, let count = user?.data?.inbox_count, count != 0 else { return }
    user?.data?.inbox_count = 0
  }

  func adjustUnread(by delta: Int, for authorization: RedditCredential.AuthorizationID?, at now: Date = Date()) {
    guard let authorization else { return }
    let base = authorization == authorizationID ? user?.data?.inbox_count : nil
    guard let current = base ?? localInboxCounts[authorization]?.count else { return }
    let updated = max(0, current + delta)
    localInboxCounts[authorization] = LocalInboxCount(count: updated, at: now)
    if authorization == authorizationID, user != nil {
      user?.data?.inbox_count = updated
    }
  }

  func reloadIfStale(olderThan interval: TimeInterval = 60, now: Date = Date()) {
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
      if let name = data?.name {
        self.persistUserName(name, authorization)
      }
      if let local = self.localInboxCounts[authorization], local.at >= started {
        data?.inbox_count = local.count
      }
      self.user = data.map { User(data: $0) }
      self.loadedAt = data == nil ? self.loadedAt : Date()
      self.state = data == nil ? .error : .ready
    }
    self.task = task
    return task
  }
}
