import Defaults
import Foundation
import Testing
@testable import HelioKit

struct KeychainCredentialStoreTests {
  private final class FakeKeychain: CredentialKeychain {
    struct Item: Equatable {
      var value: String
      var synced: Bool
    }

    struct Locked: Error {}

    var items: [String: Item] = [:]
    var isLocked = false

    func ids() throws -> [String] {
      if isLocked {
        throw Locked()
      }
      return items.keys.sorted()
    }

    func value(for id: String) throws -> String? {
      items[id]?.value
    }

    func set(_ value: String, for id: String, synced: Bool) throws {
      items[id] = Item(value: value, synced: synced)
    }

    func remove(_ id: String) throws {
      items[id] = nil
    }

    func removeAll() throws {
      items = [:]
    }
  }

  private let first = StoredCredential(id: "placeholder-a", value: "placeholder-account-a")
  private let second = StoredCredential(id: "placeholder-b", value: "placeholder-account-b")

  @Test func savingOneAccountKeepsOneAddedByAnotherDevice() throws {
    let keychain = FakeKeychain()
    let store = KeychainCredentialStore(keychain: keychain, synced: true)
    try store.save(first)
    try keychain.set(second.value, for: second.id, synced: true)

    try store.refresh(StoredCredential(id: first.id, value: "placeholder-renewed"))
    #expect(keychain.items[second.id]?.value == second.value)
    #expect(keychain.items[first.id]?.value == "placeholder-renewed")

    try store.delete(first.id)
    #expect(Array(keychain.items.keys) == [second.id])
  }

  @Test func aTokenRefreshDoesNotBringBackAnAccountRemovedElsewhere() throws {
    let keychain = FakeKeychain()
    try keychain.set(first.value, for: first.id, synced: true)
    let store = KeychainCredentialStore(keychain: keychain, synced: true)
    #expect(try store.load() == [first])
    try keychain.remove(first.id)

    try store.refresh(first)
    #expect(keychain.items.isEmpty)
    try store.save(first)
    #expect(keychain.items.count == 1)
  }

  @Test func aRefreshStillWritesAnAccountThatWasNeverSaved() throws {
    let keychain = FakeKeychain()
    try KeychainCredentialStore(keychain: keychain, synced: false).refresh(first)
    #expect(keychain.items[first.id] == .init(value: first.value, synced: false))
  }

  @Test func anUnreadableKeychainIsAFailureNotAnEmptyList() {
    let keychain = FakeKeychain()
    keychain.isLocked = true
    #expect(throws: FakeKeychain.Locked.self) { try KeychainCredentialStore(keychain: keychain, synced: true).load() }
  }

  @Test func turningSyncOffMovesEverySavedAccount() throws {
    let keychain = FakeKeychain()
    let store = KeychainCredentialStore(keychain: keychain, synced: true)
    try store.save(first)
    try store.save(second)
    try store.setSynced(false)
    #expect(keychain.items.values.allSatisfy { !$0.synced })
    #expect(keychain.items.count == 2)
  }

  @Test(arguments: [true, false]) func theOldSettingIsAdoptedOnceAndOutlivesAReset(isOn: Bool) throws {
    let suite = "KeychainCredentialStoreTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let key = Defaults.Key<Bool?>("syncsCredentials", suite: defaults)
    let behavior = Defaults.Keys.BehaviorDefSettings.name
    defaults.set("{\"iCloudSyncCredentials\":\(isOn)}", forKey: behavior)

    CredentialSync.adoptLegacyChoice(key: key, in: defaults)
    #expect(Defaults[key] == isOn)

    defaults.removeObject(forKey: behavior)
    CredentialSync.adoptLegacyChoice(key: key, in: defaults)
    #expect(Defaults[key] == isOn)
    #expect(!Defaults.Keys.resettablePreferences.map(\.name).contains(Defaults.Keys.syncsCredentials.name))
  }
}
