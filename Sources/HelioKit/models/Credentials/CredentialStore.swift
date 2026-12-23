import Foundation
import KeychainAccess
import os
import Security
#if targetEnvironment(macCatalyst)
  import HelioKeychainService
#endif

struct StoredCredential: Codable, Equatable {
  let id: String
  let value: String
}

protocol CredentialStore: AnyObject {
  func load() throws -> [StoredCredential]
  func save(_ entry: StoredCredential) throws
  func refresh(_ entry: StoredCredential) throws
  func delete(_ id: String) throws
  func removeAll() throws
}

struct KeychainStatusError: LocalizedError {
  let status: OSStatus

  var errorDescription: String? {
    let message = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown error"
    return "\(message) (\(status))"
  }
}

enum CredentialStores {
  static let logger = Logger(subsystem: "com.sertacozercan.helio", category: "Credentials")

  @MainActor
  static func live(service: String) -> CredentialStore {
    #if targetEnvironment(macCatalyst)
      if keychainIsMissingEntitlement() {
        logger.info("The keychain needs an entitlement this build lacks; storing accounts through the keychain service")
        return HelperCredentialStore(transport: MacKeychainServiceConnection())
      }
    #endif
    return KeychainCredentialStore(keychain: SystemCredentialKeychain(service: service), synced: CredentialSync.isOn)
  }

  #if targetEnvironment(macCatalyst)
    private static func keychainIsMissingEntitlement() -> Bool {
      let probe: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.sertacozercan.helio.keychain-probe",
        kSecAttrAccount as String: "probe",
      ]
      var attributes = probe
      attributes[kSecValueData as String] = Data()
      let status = SecItemAdd(attributes as CFDictionary, nil)
      if status == errSecSuccess || status == errSecDuplicateItem {
        SecItemDelete(probe as CFDictionary)
      }
      return status == errSecMissingEntitlement
    }
  #endif
}

protocol CredentialKeychain: AnyObject {
  func ids() throws -> [String]
  func value(for id: String) throws -> String?
  func set(_ value: String, for id: String, synced: Bool) throws
  func remove(_ id: String) throws
  func removeAll() throws
}

final class KeychainCredentialStore: CredentialStore {
  private let keychain: CredentialKeychain
  private var synced: Bool
  private var saved: Set<String> = []

  init(keychain: CredentialKeychain, synced: Bool) {
    self.keychain = keychain
    self.synced = synced
  }

  func load() throws -> [StoredCredential] {
    let entries = try keychain.ids().compactMap { id in
      try keychain.value(for: id).map { StoredCredential(id: id, value: $0) }
    }
    saved = Set(entries.map(\.id))
    return entries
  }

  func save(_ entry: StoredCredential) throws {
    try keychain.set(entry.value, for: entry.id, synced: synced)
    saved.insert(entry.id)
  }

  func refresh(_ entry: StoredCredential) throws {
    if saved.contains(entry.id), try keychain.value(for: entry.id) == nil {
      return
    }
    try save(entry)
  }

  func delete(_ id: String) throws {
    try keychain.remove(id)
    saved.remove(id)
  }

  func removeAll() throws {
    try keychain.removeAll()
    saved = []
  }

  func setSynced(_ synced: Bool) throws {
    self.synced = synced
    for id in try keychain.ids() {
      if let value = try keychain.value(for: id) {
        try keychain.set(value, for: id, synced: synced)
      }
    }
  }
}

final class SystemCredentialKeychain: CredentialKeychain {
  private let service: String
  private let keychain: Keychain

  init(service: String) {
    self.service = service
    keychain = Keychain(service: service)
  }

  func ids() throws -> [String] {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
      kSecMatchLimit as String: kSecMatchLimitOne,
      kSecReturnAttributes as String: true,
    ]
    var found: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &found)
    guard status != errSecItemNotFound else { return [] }
    guard status == errSecSuccess else { throw KeychainStatusError(status: status) }
    return keychain.allKeys()
  }

  func value(for id: String) throws -> String? {
    try keychain.get(id)
  }

  func set(_ value: String, for id: String, synced: Bool) throws {
    try keychain.synchronizable(synced).set(value, key: id)
  }

  func remove(_ id: String) throws {
    try keychain.remove(id)
  }

  func removeAll() throws {
    try keychain.removeAll()
  }
}

protocol KeychainServiceTransport {
  func load() throws -> Data?
  func save(_ data: Data) throws
  func delete() throws
}

final class HelperCredentialStore: CredentialStore {
  struct UnreadableAccountsError: LocalizedError {
    let reason: String

    var errorDescription: String? {
      "The saved accounts couldn't be read, so they weren't replaced: \(reason)"
    }
  }

  private let transport: KeychainServiceTransport
  private var saved: [StoredCredential]?
  private var loadFailure: String?

  init(transport: KeychainServiceTransport) {
    self.transport = transport
  }

  func load() throws -> [StoredCredential] {
    let data: Data?
    do {
      data = try transport.load()
    } catch {
      loadFailure = error.localizedDescription
      throw error
    }
    loadFailure = nil
    guard let data else {
      saved = []
      return []
    }
    guard let entries = try? JSONDecoder().decode([StoredCredential].self, from: data) else {
      CredentialStores.logger.error("The saved accounts are damaged; the next save replaces them")
      saved = nil
      return []
    }
    saved = entries
    return entries
  }

  func save(_ entry: StoredCredential) throws {
    var entries = saved ?? []
    if let index = entries.firstIndex(where: { $0.id == entry.id }) {
      entries[index] = entry
    } else {
      entries.append(entry)
    }
    try write(entries)
  }

  func refresh(_ entry: StoredCredential) throws {
    try save(entry)
  }

  func delete(_ id: String) throws {
    try write((saved ?? []).filter { $0.id != id })
  }

  private func write(_ entries: [StoredCredential]) throws {
    if let loadFailure {
      throw UnreadableAccountsError(reason: loadFailure)
    }
    guard entries != saved else { return }
    if entries.isEmpty {
      try transport.delete()
    } else {
      try transport.save(JSONEncoder().encode(entries))
    }
    saved = entries
  }

  func removeAll() throws {
    try transport.delete()
    saved = []
    loadFailure = nil
  }
}

#if targetEnvironment(macCatalyst)
  final class MacKeychainServiceConnection: KeychainServiceTransport {
    private enum ServiceError: LocalizedError {
      case noReply

      var errorDescription: String? {
        "The keychain service didn't reply"
      }
    }

    private let connection: NSXPCConnection

    init() {
      typealias InitWithServiceName = @convention(c) (AnyObject, Selector, NSString) -> NSXPCConnection
      let initializer = NSSelectorFromString("initWithServiceName:")
      let allocated: AnyObject = NSXPCConnection.perform(NSSelectorFromString("alloc")).takeUnretainedValue()
      let method = NSXPCConnection.instanceMethod(for: initializer)
      connection = unsafeBitCast(method, to: InitWithServiceName.self)(allocated, initializer, HelioKeychainServiceInfo.serviceName as NSString)
      connection.remoteObjectInterface = NSXPCInterface(with: HelioKeychainServiceProtocol.self)
      connection.resume()
    }

    private func call<Value>(_ body: (HelioKeychainServiceProtocol, @escaping (Result<Value, Error>) -> Void) -> Void) throws -> Value {
      var result: Result<Value, Error> = .failure(ServiceError.noReply)
      let proxy = connection.synchronousRemoteObjectProxyWithErrorHandler { error in
        result = .failure(error)
      }
      if let service = proxy as? HelioKeychainServiceProtocol {
        body(service) { result = $0 }
      }
      return try result.get()
    }

    func load() throws -> Data? {
      try call { service, finish in
        service.load { data, status in
          switch status {
          case errSecSuccess: finish(.success(data))
          case errSecItemNotFound: finish(.success(nil))
          default: finish(.failure(KeychainStatusError(status: status)))
          }
        }
      }
    }

    func save(_ data: Data) throws {
      try call { service, finish in
        service.save(data) { status in
          finish(status == errSecSuccess ? .success(()) : .failure(KeychainStatusError(status: status)))
        }
      }
    }

    func delete() throws {
      try call { service, finish in
        service.delete { status in
          finish(status == errSecSuccess ? .success(()) : .failure(KeychainStatusError(status: status)))
        }
      }
    }
  }
#endif
