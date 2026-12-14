import Foundation

enum ThemeBG: Codable, Hashable, Equatable {
  case color(ColorSchemes<ThemeColor>)
  case img(ColorSchemes<String>)
}
