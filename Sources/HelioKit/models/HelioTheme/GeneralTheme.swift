import Foundation

struct GeneralTheme: Codable, Hashable, Equatable {
  var navPanelBG: ThemeForegroundBG
  var tabBarBG: ThemeForegroundBG
  var floatingPanelsBG: ThemeForegroundBG
  var modalsBG: ThemeForegroundBG
  var accentColor: ColorSchemes<ThemeColor>

  var onAccentColor: ColorSchemes<ThemeColor> {
    func onAccent(_ accent: ThemeColor) -> ThemeColor {
      .init(hex: HexColor.contrast("FFFFFF", accent.hex) >= 3 ? "FFFFFF" : "000000")
    }
    return .init(light: onAccent(accentColor.light), dark: onAccent(accentColor.dark))
  }

  func needsRestart(from other: GeneralTheme) -> Bool {
    navPanelBG != other.navPanelBG || tabBarBG != other.tabBarBG
  }
}
