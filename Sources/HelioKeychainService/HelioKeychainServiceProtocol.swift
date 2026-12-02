import Foundation

@objc(HelioKeychainServiceProtocol)
public protocol HelioKeychainServiceProtocol {
  func load(reply: @escaping (Data?, Int32) -> Void)
  func save(_ data: Data, reply: @escaping (Int32) -> Void)
  func delete(reply: @escaping (Int32) -> Void)
}

public enum HelioKeychainServiceInfo {
  public static let serviceName = "com.sertacozercan.helio.keychain"
}
