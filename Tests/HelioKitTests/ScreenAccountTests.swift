import Defaults
import Foundation
import Testing
@testable import HelioKit

@MainActor
@Suite(.serialized)
struct ScreenAccountTests {
  private func credential(_ name: String, id: UUID = UUID(), grant: String? = nil) -> RedditCredential {
    RedditCredential(id: id, signIn: .init(app: .init(id: "placeholder-client-id"), refreshToken: grant ?? "placeholder-\(name)-grant"), user: RedditUser(id: name, name: "placeholder-\(name)"))
  }

  private func manager(_ credentials: [RedditCredential]) -> RedditCredentialsManager {
    RedditCredentialsManager(credentials: credentials, owners: AccountOwners(load: { [:] }, save: { _ in }, forget: { _, _ in }))
  }

  private func withSelection(_ id: UUID?, _ operation: () throws -> Void) rethrows {
    let previous = Defaults[.GeneralDefSettings].redditCredentialSelectedID
    defer { Defaults[.GeneralDefSettings].redditCredentialSelectedID = previous }
    Defaults[.GeneralDefSettings].redditCredentialSelectedID = id
    try operation()
  }

  @Test func aScreenKeepsItsAccountWhenAnotherIsSelected() throws {
    let first = credential("first"), second = credential("second")
    let manager = manager([first, second])
    try withSelection(first.id) {
      let opened = try #require(ScreenAccount(manager.selectedCredential))
      Defaults[.GeneralDefSettings].redditCredentialSelectedID = second.id
      #expect(manager.selectedCredential?.id == second.id)
      #expect(opened.credential(in: manager)?.id == first.id)
    }
  }

  @Test func aScreenFollowsTheSameUsersNewSignInAndNobodyElses() throws {
    let first = credential("first")
    let manager = manager([first])
    try withSelection(first.id) {
      let opened = try #require(ScreenAccount(first))
      let renewed = credential("first", id: first.id, grant: "placeholder-renewed-grant")
      manager.saveCred(renewed)
      #expect(opened.credential(in: manager)?.authorizationID == renewed.authorizationID)

      manager.saveCred(credential("second", id: first.id))
      #expect(opened.credential(in: manager) == nil)
    }
  }

  @Test func aScreenHasNoAccountAfterItsAccountIsRemoved() throws {
    let first = credential("first"), second = credential("second")
    let manager = manager([first, second])
    try withSelection(first.id) {
      let opened = try #require(ScreenAccount(first))
      manager.deleteCred(first)
      #expect(manager.selectedCredential?.id == second.id)
      #expect(opened.credential(in: manager) == nil)
    }
  }
}
