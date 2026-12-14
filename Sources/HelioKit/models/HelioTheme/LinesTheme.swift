import Foundation

enum LineTypeTheme: Codable, Hashable {
  case line, fancy, no
}

struct LineTheme: Codable, Hashable {
  var style: LineTypeTheme = .no
  var thickness: CGFloat
  var color: ColorSchemes<ThemeColor>
}

extension LineTheme {
  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.style = try container.decodeIfPresent(LineTypeTheme.self, forKey: .style) ?? .no
    self.thickness = try container.decodeIfPresent(CGFloat.self, forKey: .thickness) ?? 0.5
    self.color = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .color) ?? defaultThemeDividerColor
  }
}
