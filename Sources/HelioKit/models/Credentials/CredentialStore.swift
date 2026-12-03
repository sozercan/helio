import Defaults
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
  func replace(with entries: [StoredCredential]) throws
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
    let keychain = Keychain(service: service).synchronizable(Defaults[.BehaviorDefSettings].iCloudSyncCredentials)
    #if targetEnvironment(macCatalyst)
      if keychainIsMissingEntitlement() {
        logger.info("The keychain needs an entitlement this build lacks; storing accounts through the keychain service")
        return HelperCredentialStore(transport: MacKeychainServiceConnection())
      }
    #endif
    return KeychainCredentialStore(keychain: keychain)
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

final class KeychainCredentialStore: CredentialStore {
  private let keychain: Keychain

  init(keychain: Keychain) {
    self.keychain = keychain
  }

  func load() -> [StoredCredential] {
    keychain.allKeys().compactMap { key in
      keychain[key].map { StoredCredential(id: key, value: $0) }
    }
  }

  func replace(with entries: [StoredCredential]) throws {
    let ids = Set(entries.map(\.id))
    for key in keychain.allKeys() where !ids.contains(key) {
      try keychain.remove(key)
    }
    for entry in entries {
      try keychain.set(entry.value, key: entry.id)
    }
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

  func replace(with entries: [StoredCredential]) throws {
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
