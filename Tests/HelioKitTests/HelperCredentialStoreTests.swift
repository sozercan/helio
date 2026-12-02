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

    #expect(HelperCredentialStore(transport: service).load() == [first, second])
  }

  @Test func emptyServiceLoadsNoAccounts() {
    #expect(HelperCredentialStore(transport: FakeService()).load().isEmpty)
  }

  @Test func unchangedAccountsAreNotWrittenAgain() throws {
    let service = FakeService()
    let store = HelperCredentialStore(transport: service)
    _ = store.load()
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
    #expect(HelperCredentialStore(transport: service).load().isEmpty)
  }

  @Test func failedLoadStillWritesTheNextSave() throws {
    let service = FakeService()
    service.failure = errSecAuthFailed
    let store = HelperCredentialStore(transport: service)
    #expect(store.load().isEmpty)

    service.failure = nil
    try store.replace(with: [])
    #expect(service.deletes == 1)
  }

  @Test func failedSaveIsRetriedOnTheNextSync() throws {
    let service = FakeService()
    let store = HelperCredentialStore(transport: service)
    _ = store.load()
    service.failure = errSecAuthFailed
    #expect(throws: KeychainStatusError.self) { try store.replace(with: [first]) }

    service.failure = nil
    try store.replace(with: [first])
    #expect(HelperCredentialStore(transport: service).load() == [first])
  }
}
