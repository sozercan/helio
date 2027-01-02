import Foundation

struct GeneralTheme: ThemePart {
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

  var accentFill: ColorSchemes<ThemeColor> {
    func fill(_ accent: ThemeColor, behind label: ThemeColor) -> ThemeColor {
      .init(hex: HexColor.readable(accent.hex, on: [label.hex], minimum: 4.5))
    }
    let label = onAccentColor
    return .init(light: fill(accentColor.light, behind: label.light), dark: fill(accentColor.dark, behind: label.dark))
  }

  func needsRestart(from other: GeneralTheme) -> Bool {
    navPanelBG != other.navPanelBG || tabBarBG != other.tabBarBG
  }
}

extension GeneralTheme {
  init(from decoder: Decoder, over base: Self) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.navPanelBG = try container.decode(.navPanelBG, over: base.navPanelBG)
    self.tabBarBG = try container.decode(.tabBarBG, over: base.tabBarBG)
    self.floatingPanelsBG = try container.decode(.floatingPanelsBG, over: base.floatingPanelsBG)
    self.modalsBG = try container.decode(.modalsBG, over: base.modalsBG)
    self.accentColor = try container.decode(.accentColor, over: base.accentColor)
  }
}
