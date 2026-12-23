import Defaults
import Foundation

@MainActor
@Observable
final class HiddenContent {
  static let shared = HiddenContent()

  struct AccountState: Equatable {
    var overrides: [String: Bool] = [:]
  }

  struct Snapshot: Equatable {
    var postIDs: Set<String> = []
    var authors: Set<String> = []
    var unhiddenIDs: Set<String> = []
  }

  private(set) var states: [RedditCredential.AuthorizationID: AccountState] = [:]
  private var blockedAuthors: [String: Set<String>]
  private let saveBlockedAuthors: @MainActor ([String: Set<String>]) -> Void
  private var pending: Set<String> = []

  func begin(_ fullname: String, for authorization: RedditCredential.AuthorizationID) -> Bool {
    pending.insert("\(authorization.credentialID.uuidString):\(authorization.grantID.base64EncodedString()):\(fullname)").inserted
  }

  func end(_ fullname: String, for authorization: RedditCredential.AuthorizationID) {
    pending.remove("\(authorization.credentialID.uuidString):\(authorization.grantID.base64EncodedString()):\(fullname)")
  }

  private let currentAuthorization: @MainActor () -> RedditCredential.AuthorizationID?

  init(
    currentAuthorization: @escaping @MainActor () -> RedditCredential.AuthorizationID? = { RedditCredentialsManager.shared.selectedCredential?.authorizationID },
    blockedAuthors: [String: Set<String>] = Defaults[.blockedAuthors],
    saveBlockedAuthors: @escaping @MainActor ([String: Set<String>]) -> Void = { Defaults[.blockedAuthors] = $0 },
  ) {
    self.currentAuthorization = currentAuthorization
    self.blockedAuthors = blockedAuthors
    self.saveBlockedAuthors = saveBlockedAuthors
  }

  private var current: AccountState {
    currentAuthorization().flatMap { states[$0] } ?? AccountState()
  }

  func override(for fullname: String, account: RedditCredential.AuthorizationID?) -> Bool? {
    account.flatMap { states[$0]?.overrides[fullname] }
  }

  func setHidden(_ hidden: Bool, fullname: String, for authorization: RedditCredential.AuthorizationID) {
    states[authorization, default: AccountState()].overrides[fullname] = hidden
  }

  func blocked(_ author: String, for authorization: RedditCredential.AuthorizationID) {
    blockedAuthors[authorization.credentialID.uuidString, default: []].insert(author.lowercased())
    saveBlockedAuthors(blockedAuthors)
  }

  func forget(_ credentialID: UUID) {
    states = states.filter { $0.key.credentialID != credentialID }
    guard blockedAuthors.removeValue(forKey: credentialID.uuidString) != nil else { return }
    saveBlockedAuthors(blockedAuthors)
  }

  private var currentBlockedAuthors: Set<String> {
    currentAuthorization().flatMap { blockedAuthors[$0.credentialID.uuidString] } ?? []
  }

  func isBlocked(_ author: String?) -> Bool {
    guard let author, !author.isEmpty else { return false }
    return currentBlockedAuthors.contains(author.lowercased())
  }

  var snapshot: Snapshot {
    let state = current
    return Snapshot(postIDs: Set(state.overrides.filter(\.value).keys), authors: currentBlockedAuthors, unhiddenIDs: Set(state.overrides.filter { !$0.value }.keys))
  }
}

@MainActor
extension Post {
  func isHidden(for account: RedditCredential.AuthorizationID?) -> Bool {
    guard let data else { return false }
    return HiddenContent.shared.override(for: data.name, account: account) ?? data.hidden
  }

  func toggleHidden(account: RedditCredential?) async -> Bool {
    guard let fullname = data?.name, let account, let authorization = account.authorizationID else { return false }
    let hide = !isHidden(for: authorization)
    guard HiddenContent.shared.begin(fullname, for: authorization) else { return false }
    defer { HiddenContent.shared.end(fullname, for: authorization) }
    guard await RedditAPI.shared.setHidden(hide, fullname: fullname, account: account), RedditCredentialsManager.shared.containsAuthorization(authorization) else { return false }
    HiddenContent.shared.setHidden(hide, fullname: fullname, for: authorization)
    return true
  }
}
