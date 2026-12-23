import Foundation

protocol ThemePart: Encodable, Hashable {
  init(from decoder: Decoder, over base: Self) throws
}

extension KeyedDecodingContainer {
  func decode<Part: ThemePart>(_ key: Key, over base: Part) throws -> Part {
    guard contains(key), try !decodeNil(forKey: key) else { return base }
    return try Part(from: superDecoder(forKey: key), over: base)
  }

  func decode<Value: Decodable>(_ key: Key, over base: Value) throws -> Value {
    try decodeIfPresent(Value.self, forKey: key) ?? base
  }
}
