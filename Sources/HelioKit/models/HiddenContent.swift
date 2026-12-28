import Defaults
import Foundation

@MainActor
@Observable
final class HiddenContent {
  static let shared = HiddenContent()

  struct Snapshot: Equatable {
    var postIDs: Set<String> = []
    var authors: Set<String> = []
    var unhiddenIDs: Set<String> = []
  }

  private var blockedAuthors: [String: Set<String>]
  private let saveBlockedAuthors: @MainActor ([String: Set<String>]) -> Void
  @ObservationIgnored private let marks: ThingMarks
  private let currentAuthorization: @MainActor () -> RedditCredential.AuthorizationID?

  init(
    marks: ThingMarks = .shared,
    currentAuthorization: @escaping @MainActor () -> RedditCredential.AuthorizationID? = { RedditCredentialsManager.shared.selectedCredential?.authorizationID },
    blockedAuthors: [String: Set<String>] = Defaults[.blockedAuthors],
    saveBlockedAuthors: @escaping @MainActor ([String: Set<String>]) -> Void = { Defaults[.blockedAuthors] = $0 },
  ) {
    self.marks = marks
    self.currentAuthorization = currentAuthorization
    self.blockedAuthors = blockedAuthors
    self.saveBlockedAuthors = saveBlockedAuthors
  }

  func blocked(_ author: String, for authorization: RedditCredential.AuthorizationID) {
    blockedAuthors[authorization.credentialID.uuidString, default: []].insert(author.lowercased())
    saveBlockedAuthors(blockedAuthors)
  }

  func forget(_ credentialID: UUID) {
    guard blockedAuthors.removeValue(forKey: credentialID.uuidString) != nil else { return }
    saveBlockedAuthors(blockedAuthors)
  }

  var currentBlockedAuthors: Set<String> {
    guard !blockedAuthors.isEmpty else { return [] }
    return currentAuthorization().flatMap { blockedAuthors[$0.credentialID.uuidString] } ?? []
  }

  func isBlocked(_ author: String?, in authors: Set<String>? = nil) -> Bool {
    guard let author, !author.isEmpty else { return false }
    let authors = authors ?? currentBlockedAuthors
    return !authors.isEmpty && authors.contains(author.lowercased())
  }

  var snapshot: Snapshot {
    let hidden = marks.hidden(for: currentAuthorization())
    func fullnames(hidden wanted: Bool) -> Set<String> {
      Set(hidden.filter { $0.value == wanted }.map(\.key.fullname))
    }
    return Snapshot(postIDs: fullnames(hidden: true), authors: currentBlockedAuthors, unhiddenIDs: fullnames(hidden: false))
  }
}

@MainActor
extension Post {
  func isHidden(for account: RedditCredential.AuthorizationID?) -> Bool {
    guard let data else { return false }
    return ThingMarks.shared.hidden(for: account)[identity] ?? data.hidden
  }

  func toggleHidden(account: RedditCredential?) async -> Bool {
    guard data != nil, let account, let authorization = account.authorizationID else { return false }
    let hide = !isHidden(for: authorization)
    let marks = ThingMarks.shared
    guard marks.beginHiding(identity, for: authorization) else { return false }
    defer { marks.endHiding(identity, for: authorization) }
    guard await RedditAPI.shared.setHidden(hide, fullname: fullname, account: account), RedditCredentialsManager.shared.containsAuthorization(authorization) else { return false }
    marks.setHidden(hide, identity, for: authorization)
    return true
  }
}
