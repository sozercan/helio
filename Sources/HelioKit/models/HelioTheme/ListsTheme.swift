import Foundation

struct ListsTheme: ThemePart {
  var bg: ThemeBG
  var foreground: ThemeForegroundBG
  var dividersColors: ColorSchemes<ThemeColor>
}

extension ListsTheme {
  init(from decoder: Decoder, over base: Self) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.bg = try container.decode(.bg, over: base.bg)
    self.foreground = try container.decode(.foreground, over: base.foreground)
    self.dividersColors = try container.decode(.dividersColors, over: base.dividersColors)
  }
}
