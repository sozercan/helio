import Foundation

protocol ThemePart: Encodable, Hashable {
  init(from decoder: Decoder, over base: Self) throws
}

extension KeyedDecodingContainer {
  func decode<Part: ThemePart>(_ key: Key, over base: Part) throws -> Part {
    guard contains(key), try !decodeNil(forKey: key) else { return base }
    return try Part(from: superDecoder(forKey: key), over: base)
  }

  func decode(_ key: Key, over base: ColorSchemes<ThemeColor>) throws -> ColorSchemes<ThemeColor> {
    guard let colors = try decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: key) else { return base }
    return .init(light: colors.light.keepingHighContrast(of: base.light), dark: colors.dark.keepingHighContrast(of: base.dark))
  }

  func decode<Value: Decodable>(_ key: Key, over base: Value) throws -> Value {
    try decodeIfPresent(Value.self, forKey: key) ?? base
  }
}
