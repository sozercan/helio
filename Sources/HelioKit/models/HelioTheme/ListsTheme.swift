import Foundation

struct ListsTheme: Codable, Hashable {
  var bg: ThemeBG
  var foreground: ThemeForegroundBG
  var dividersColors: ColorSchemes<ThemeColor>
}

extension ListsTheme {
  init(from decoder: Decoder) throws {
    let t = defaultTheme.lists
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.bg = try container.decodeIfPresent(ThemeBG.self, forKey: .bg) ?? t.bg
    self.foreground = try container.decodeIfPresent(ThemeForegroundBG.self, forKey: .foreground) ?? t.foreground
    self.dividersColors = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .dividersColors) ?? t.dividersColors
  }
}
