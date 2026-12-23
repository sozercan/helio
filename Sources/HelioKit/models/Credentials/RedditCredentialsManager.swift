import Alamofire
import Combine
import Defaults
import Foundation
import KeychainAccess
import os
import SwiftUI
import Synchronization

final class InstalledCredentials: Sendable {
  private let credentials = Mutex<[RedditCredential]?>(nil)

  var current: [RedditCredential]? {
    credentials.withLock { $0 }
  }

  func publish(_ updated: [RedditCredential]) {
    credentials.withLock { $0 = updated }
  }

  func installed(_ id: UUID) -> RedditCredential? {
    current?.first { $0.id == id }
  }

  func selected(_ id: UUID?) -> RedditCredential? {
    current.flatMap { RedditCredentialsManager.selected(id, in: $0) }
  }
}

private let liveInstalled = InstalledCredentials()

@MainActor
@Observable
final class RedditCredentialsManager {
  static let shared = RedditCredentialsManager()
  static let profile = SelectedAccountProfile()
  @ObservationIgnored private var syncingAccounts: Set<RedditCredential.AuthorizationID> = []
  static func getById(_ credID: UUID) -> RedditCredential? {
    RedditCredentialsManager.shared.credentials.first(where: { $0.id == credID })
  }

  nonisolated static func installed(_ credID: UUID) async -> RedditCredential? {
    if liveInstalled.current != nil {
      return liveInstalled.installed(credID)
    }
    return await MainActor.run { getById(credID) }
  }

  nonisolated static var selectedAccountID: UUID? {
    let id = Defaults[.GeneralDefSettings].redditCredentialSelectedID
    return liveInstalled.selected(id)?.id ?? id
  }

  nonisolated static func selected(_ id: UUID?, in credentials: [RedditCredential]) -> RedditCredential? {
    credentials.first { $0.id == id } ?? credentials.first(where: \.isSignedIn) ?? credentials.first
  }

  static let oldKeychainServiceString = "com.sertacozercan.helio.reddit-credentials"
  static let keychainServiceString = "com.sertacozercan.helio.reddit-multi-credentials"
  private let persistence: CredentialStore?
  var supportsCredentialSync: Bool {
    persistence is KeychainCredentialStore
  }

  private let reloadSelectedProfile: @MainActor () -> Void
  private let owners: AccountOwners
  private let installed: InstalledCredentials?
  @ObservationIgnored private let authorizations = Mutex<Set<RedditCredential.AuthorizationID>>([])
  private(set) var credentials: [RedditCredential] = []
  @ObservationIgnored private var unsaved: Set<UUID> = []
  @ObservationIgnored private(set) var savedAccountsAreUnreadable = false
  var validCredentials: [RedditCredential] {
    credentials.filter(\.isSignedIn)
  }

  var selectedCredential: RedditCredential? {
    selectedCredential(id: Defaults[.GeneralDefSettings].redditCredentialSelectedID)
  }

  func selectedCredential(id: UUID?) -> RedditCredential? {
    Self.selected(id, in: credentials)
  }

  private func repairSelection() {
    if let selected = selectedCredential, selected.id != Defaults[.GeneralDefSettings].redditCredentialSelectedID {
      Defaults[.GeneralDefSettings].redditCredentialSelectedID = selected.id
    }
  }

  @discardableResult
  private func store(_ action: String, _ operation: (CredentialStore) throws -> Void) -> Bool {
    guard let persistence else { return true }
    do {
      try operation(persistence)
      return true
    } catch {
      Logger(subsystem: "com.sertacozercan.helio", category: "Credentials").error("Keychain \(action, privacy: .public) failed: \(error.localizedDescription)")
      return false
    }
  }

  private func persist(_ credential: RedditCredential, _ write: (CredentialStore, StoredCredential) throws -> Void) {
    let waiting = credentials.filter { unsaved.contains($0.id) && $0.id != credential.id }
    persistOnly(credential, write)
    for credential in waiting {
      persistOnly(credential) { try $0.save($1) }
    }
  }

  private func persistOnly(_ credential: RedditCredential, _ write: (CredentialStore, StoredCredential) throws -> Void) {
    guard let value = credential.toStr() else { return }
    let entry = StoredCredential(id: credential.id.uuidString, value: value)
    if store("save", { try write($0, entry) }) {
      unsaved.remove(credential.id)
    } else {
      unsaved.insert(credential.id)
    }
  }

  func setCredentialSync(_ isOn: Bool) {
    Defaults[.syncsCredentials] = isOn
    store("sync change") { try ($0 as? KeychainCredentialStore)?.setSynced(isOn) }
  }

  init(credentials: [RedditCredential], installed: InstalledCredentials? = nil, owners: AccountOwners? = nil, reloadSelectedProfile: @escaping @MainActor () -> Void = {}) {
    persistence = nil
    self.installed = installed
    self.reloadSelectedProfile = reloadSelectedProfile
    self.owners = owners ?? AccountOwners(load: { [:] }, save: { _ in }, forget: { _ in })
    self.credentials = credentials
    authorizations.withLock { $0 = Set(credentials.compactMap(\.authorizationID)) }
    installed?.publish(credentials)
    credentials.forEach(self.owners.settle)
  }

  nonisolated func containsAuthorization(_ authorization: RedditCredential.AuthorizationID) -> Bool {
    authorizations.withLock { $0.contains(authorization) }
  }

  nonisolated func withCurrentAuthorization<Result>(_ authorization: RedditCredential.AuthorizationID, _ commit: () throws -> Result) rethrows -> Result? {
    try authorizations.withLock { current in
      guard current.contains(authorization) else { return nil }
      return try commit()
    }
  }

  private func publishCredentials(_ updated: [RedditCredential]) {
    let ids = Set(updated.compactMap(\.authorizationID))
    if ids != Set(credentials.compactMap(\.authorizationID)) {
      authorizations.withLock { $0 = ids }
    }
    credentials = updated
    installed?.publish(updated)
  }

  func confirmUser(_ user: RedditUser, for authorization: RedditCredential.AuthorizationID) {
    guard let index = credentials.firstIndex(where: { $0.authorizationID == authorization }), credentials[index].user != user else { return }
    let wasKnown = credentials[index].user != nil
    var updated = credentials
    updated[index].user = user
    publishCredentials(updated)
    if wasKnown {
      owners.record(updated[index])
    } else {
      owners.settle(updated[index])
    }
    persist(updated[index]) { try $0.refresh($1) }
  }

  func account(forAPIApp appID: String) -> RedditCredential? {
    let matches = credentials.filter { $0.apiApp?.id == appID }
    return matches.first { $0.id == selectedCredential?.id } ?? matches.first { !$0.isSignedIn } ?? matches.first
  }

  @discardableResult
  func markSubscriptionsSynced(for credential: RedditCredential, at date: Date = Date()) -> Bool {
    guard let authorization = credential.authorizationID, containsAuthorization(authorization) else { return false }
    Defaults[.subsSyncedAt][credential.id.uuidString] = date
    return true
  }

  init() {
    let store = CredentialStores.live(service: Self.keychainServiceString)
    persistence = store
    installed = liveInstalled
    reloadSelectedProfile = { Self.profile.reload() }
    owners = .live
    let okc = Keychain(service: Self.oldKeychainServiceString)

    let oldApiAppID = okc["apiAppID"]
    let oldApiAppSecret = okc["apiAppSecret"]
    let oldRefreshToken = okc["refreshToken"]

    var importedCredential: RedditCredential? = nil
    if oldApiAppID != nil || oldApiAppSecret != nil || oldRefreshToken != nil {
      importedCredential = RedditCredential(signIn: .init(app: .init(id: oldApiAppID ?? "", secret: oldApiAppSecret ?? ""), refreshToken: oldRefreshToken))
    }

    if let importedCredential {
      credentials.append(importedCredential)
      Defaults[.GeneralDefSettings].redditCredentialSelectedID = importedCredential.id
    }

    do {
      for entry in try store.load() {
        if let decodedCred = entry.value.toObj(RedditCredential.self) {
          credentials.append(decodedCred)
        } else {
          Logger(subsystem: "com.sertacozercan.helio", category: "Credentials").error("Kept a saved account this version can't read")
        }
      }
    } catch {
      savedAccountsAreUnreadable = true
      Logger(subsystem: "com.sertacozercan.helio", category: "Credentials").error("Couldn't read the saved accounts: \(error.localizedDescription, privacy: .public)")
    }

    if let importedCredential {
      persist(importedCredential) { try $0.save($1) }
    }
    if unsaved.isEmpty {
      for key in ["apiAppID", "apiAppSecret", "refreshToken", "accessToken"] {
        try? okc.remove(key)
      }
    }

    authorizations.withLock { $0 = Set(credentials.compactMap(\.authorizationID)) }
    liveInstalled.publish(credentials)
    if !savedAccountsAreUnreadable {
      repairSelection()
    }
    credentials.forEach(owners.settle)
  }

  static let subsSyncInterval: TimeInterval = 60 * 60

  func updateMe() {
    reloadSelectedProfile()
    guard persistence != nil, let credential = selectedCredential, let authorization = credential.authorizationID else { return }
    if let syncedAt = Defaults[.subsSyncedAt][credential.id.uuidString], Date().timeIntervalSince(syncedAt) < Self.subsSyncInterval {
      return
    }
    guard syncingAccounts.insert(authorization).inserted else { return }
    Task(priority: .utility) {
      defer { self.syncingAccounts.remove(authorization) }
      async let subsSynced = RedditAPI.shared.fetchSubsAndSyncCoreData(account: credential)
      async let multisSynced = RedditAPI.shared.fetchMyMultis(account: credential)
      if await subsSynced, await multisSynced {
        self.markSubscriptionsSynced(for: credential)
      }
    }
  }

  func saveCred(_ cred: RedditCredential, forceCreate: Bool = true) {
    let index = credentials.firstIndex { $0.id == cred.id }
    guard index != nil || forceCreate else { return }
    let previousAuthorization = selectedCredential?.authorizationID
    let hadSelection = credentials.contains { $0.id == Defaults[.GeneralDefSettings].redditCredentialSelectedID }
    if persistence != nil, Defaults[.GeneralDefSettings].onboardingState != .dismissed {
      Defaults[.GeneralDefSettings].onboardingState = .dismissed
      for window in WindowState.windows {
        window.nav.presentingSheetsQueue.removeAll { $0 == .onboarding }
      }
    }
    var updated = credentials
    if let index {
      updated[index] = cred
    } else {
      updated.append(cred)
    }
    publishCredentials(updated)
    owners.settle(cred)
    if !hadSelection {
      Defaults[.GeneralDefSettings].redditCredentialSelectedID = cred.id
    }
    persist(cred) { try $0.save($1) }
    if previousAuthorization != selectedCredential?.authorizationID {
      updateMe()
    }
  }

  func saveDraft(_ draft: CredentialDraft) {
    guard draft.hasChanges else { return }
    saveCred(draft.account)
  }

  func updateWebAccessToken(_ token: RedditCredential.AccessToken?, cookies: String?, renewedFrom: String, for authorization: RedditCredential.AuthorizationID) {
    guard let index = credentials.firstIndex(where: { $0.id == authorization.credentialID }) else { return }
    var current = credentials[index]
    guard current.updateWebAccessToken(token, cookies: cookies, renewedFrom: renewedFrom, for: authorization), current != credentials[index] else { return }
    var updated = credentials
    updated[index] = current
    publishCredentials(updated)
    persist(current) { try $0.refresh($1) }
    if token == nil, selectedCredential?.id == authorization.credentialID {
      reloadSelectedProfile()
    }
  }

  func updateAccessToken(_ token: RedditCredential.AccessToken?, for authorization: RedditCredential.AuthorizationID) {
    guard let index = credentials.firstIndex(where: { $0.id == authorization.credentialID }) else { return }
    var current = credentials[index]
    guard current.updateAccessToken(token, for: authorization), current != credentials[index] else { return }
    var updated = credentials
    updated[index] = current
    publishCredentials(updated)
    persist(current) { try $0.refresh($1) }
    if token == nil, selectedCredential?.id == authorization.credentialID {
      reloadSelectedProfile()
    }
  }

  func deleteCred(_ cred: RedditCredential) {
    let previousAuthorization = selectedCredential?.authorizationID
    withAnimation {
      publishCredentials(credentials.filter { $0.id != cred.id })
    }
    owners.forget(cred)
    Defaults[.GeneralDefSettings].redditCredentialSelectedID = selectedCredential?.id
    store("delete") { try $0.delete(cred.id.uuidString) }
    if previousAuthorization != selectedCredential?.authorizationID {
      updateMe()
    }
  }

  func wipeAllCredentials() {
    let removed = credentials
    withAnimation { publishCredentials([]) }
    removed.forEach(owners.forget)
    reloadSelectedProfile()
    guard let persistence else { return }
    do {
      try persistence.removeAll()
      savedAccountsAreUnreadable = false
    } catch {
      Logger(subsystem: "com.sertacozercan.helio", category: "Credentials").error("Keychain wipe failed: \(error.localizedDescription)")
    }
  }
}
