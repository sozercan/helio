import CryptoKit
import Foundation

enum ThemeID: Hashable {
  case preset(String)
  case imported(UUID)

  static func derived(fromFileID fileID: String, copy: Int = 0) -> UUID {
    if copy == 0, let id = UUID(uuidString: fileID) {
      return id
    }
    let digest = Array(SHA256.hash(data: Data("\(fileID)#\(copy)".utf8)))
    return digest.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
  }
}
