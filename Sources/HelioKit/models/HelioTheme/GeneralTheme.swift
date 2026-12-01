import Foundation

struct GeneralTheme: Codable, Hashable, Equatable {
  var navPanelBG: ThemeForegroundBG
  var tabBarBG: ThemeForegroundBG
  var floatingPanelsBG: ThemeForegroundBG
  var modalsBG: ThemeForegroundBG
  var accentColor: ColorSchemes<ThemeColor>

  func needsRestart(from other: GeneralTheme) -> Bool {
    navPanelBG != other.navPanelBG || tabBarBG != other.tabBarBG
  }
}
