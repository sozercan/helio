import Foundation
import Security
import Testing
@testable import HelioKit

struct HelperCredentialStoreTests {
  private final class FakeService: KeychainServiceTransport {
    var data: Data?
    var saves = 0
    var deletes = 0
    var failure: OSStatus?

    func load() throws -> Data? {
      if let failure {
        throw KeychainStatusError(status: failure)
      }
      return data
    }

    func save(_ data: Data) throws {
      if let failure {
        throw KeychainStatusError(status: failure)
      }
      self.data = data
      saves += 1
    }

    func delete() throws {
      if let failure {
        throw KeychainStatusError(status: failure)
      }
      data = nil
      deletes += 1
    }
  }

  private let first = StoredCredential(id: "B-placeholder-id", value: "placeholder-account-b")
  private let second = StoredCredential(id: "A-placeholder-id", value: "placeholder-account-a")

  @Test func savedAccountsLoadInTheSameOrderInANewStore() throws {
    let service = FakeService()
    try HelperCredentialStore(transport: service).replace(with: [first, second])

    #expect(try HelperCredentialStore(transport: service).load() == [first, second])
  }

  @Test func emptyServiceLoadsNoAccounts() throws {
    #expect(try HelperCredentialStore(transport: FakeService()).load().isEmpty)
  }

  @Test func unchangedAccountsAreNotWrittenAgain() throws {
    let service = FakeService()
    let store = HelperCredentialStore(transport: service)
    _ = try store.load()
    try store.replace(with: [first])
    try store.replace(with: [first])
    #expect(service.saves == 1)

    try store.replace(with: [first, second])
    #expect(service.saves == 2)
  }

  @Test func removingEveryAccountDeletesTheItem() throws {
    let service = FakeService()
    let store = HelperCredentialStore(transport: service)
    try store.replace(with: [first])
    try store.replace(with: [])

    #expect(service.data == nil)
    #expect(service.deletes == 1)
    #expect(try HelperCredentialStore(transport: service).load().isEmpty)
  }

  @Test func failedLoadNeverReplacesTheSavedAccounts() throws {
    let service = FakeService()
    service.data = try JSONEncoder().encode([first, second])
    let saved = service.data
    service.failure = errSecUserCanceled
    let store = HelperCredentialStore(transport: service)
    #expect(throws: KeychainStatusError.self) { try store.load() }

    service.failure = nil
    #expect(throws: HelperCredentialStore.UnreadableAccountsError.self) { try store.replace(with: [first]) }
    #expect(throws: HelperCredentialStore.UnreadableAccountsError.self) { try store.replace(with: []) }
    #expect(service.data == saved)
    #expect(service.saves == 0)
    #expect(service.deletes == 0)
  }

  @Test func removingAllAccountsAfterAFailedLoadResetsTheStore() throws {
    let service = FakeService()
    service.failure = errSecUserCanceled
    let store = HelperCredentialStore(transport: service)
    #expect(throws: KeychainStatusError.self) { try store.load() }

    service.failure = nil
    try store.removeAll()
    try store.replace(with: [first])
    #expect(try HelperCredentialStore(transport: service).load() == [first])
  }

  @Test func damagedItemIsReplacedByTheNextSave() throws {
    let service = FakeService()
    service.data = Data("not accounts".utf8)
    let store = HelperCredentialStore(transport: service)
    #expect(try store.load().isEmpty)

    try store.replace(with: [first])
    #expect(try HelperCredentialStore(transport: service).load() == [first])
  }

  @Test func failedSaveIsRetriedOnTheNextSync() throws {
    let service = FakeService()
    let store = HelperCredentialStore(transport: service)
    _ = try store.load()
    service.failure = errSecAuthFailed
    #expect(throws: KeychainStatusError.self) { try store.replace(with: [first]) }

    service.failure = nil
    try store.replace(with: [first])
    #expect(try HelperCredentialStore(transport: service).load() == [first])
  }
}
