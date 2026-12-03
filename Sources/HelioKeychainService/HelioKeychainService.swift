#if os(macOS)
  import Foundation
  import Security

  final class LoginKeychainItem: NSObject, HelioKeychainServiceProtocol {
    private static let item: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "com.sertacozercan.helio.reddit-accounts",
      kSecAttrAccount as String: "accounts",
    ]

    func load(reply: @escaping (Data?, Int32) -> Void) {
      var query = Self.item
      query[kSecReturnData as String] = true
      query[kSecMatchLimit as String] = kSecMatchLimitOne
      var result: AnyObject?
      let status = SecItemCopyMatching(query as CFDictionary, &result)
      reply(result as? Data, status)
    }

    func save(_ data: Data, reply: @escaping (Int32) -> Void) {
      let status = SecItemUpdate(Self.item as CFDictionary, [kSecValueData as String: data] as CFDictionary)
      guard status == errSecItemNotFound else {
        reply(status)
        return
      }
      var attributes = Self.item
      attributes[kSecValueData as String] = data
      attributes[kSecAttrLabel as String] = "Helio Reddit accounts"
      reply(SecItemAdd(attributes as CFDictionary, nil))
    }

    func delete(reply: @escaping (Int32) -> Void) {
      let status = SecItemDelete(Self.item as CFDictionary)
      reply(status == errSecItemNotFound ? errSecSuccess : status)
    }
  }

  enum ClientPolicy {
    case anyClient
    case requirement(String)
    case refuse

    static func forOwnSignature() -> ClientPolicy {
      var code: SecCode?
      var staticCode: SecStaticCode?
      var information: CFDictionary?
      guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
            SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
            SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
            let information = information as? [String: Any]
      else { return .refuse }
      guard let team = information[kSecCodeInfoTeamIdentifier as String] as? String else { return .anyClient }
      return .requirement("anchor apple generic and certificate leaf[subject.OU] = \"\(team)\"")
    }
  }

  final class KeychainServiceDelegate: NSObject, NSXPCListenerDelegate {
    private let policy = ClientPolicy.forOwnSignature()

    func listener(_: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
      switch policy {
      case .refuse:
        return false
      case let .requirement(requirement):
        connection.setCodeSigningRequirement(requirement)
      case .anyClient:
        break
      }
      connection.exportedInterface = NSXPCInterface(with: HelioKeychainServiceProtocol.self)
      connection.exportedObject = LoginKeychainItem()
      connection.resume()
      return true
    }
  }

  public enum HelioKeychainService {
    public static func run() {
      let delegate = KeychainServiceDelegate()
      let listener = NSXPCListener.service()
      listener.delegate = delegate
      withExtendedLifetime(delegate) {
        listener.resume()
      }
    }
  }
#endif
