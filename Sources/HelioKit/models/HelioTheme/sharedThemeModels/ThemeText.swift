import Foundation

struct ThemeText: Codable, Hashable {
  var size: CGFloat
  var color: ColorSchemes<ThemeColor>
  var weight: CodableFontWeight = .regular
}

extension ThemeText {
  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.size = try container.decodeIfPresent(CGFloat.self, forKey: .size) ?? 16
    self.color = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .color) ?? themeFontPrimary
    self.weight = try container.decodeIfPresent(CodableFontWeight.self, forKey: .weight) ?? .regular
  }
}
