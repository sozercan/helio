import Foundation
import SwiftUI

struct ColorSchemes<Thing: Codable & Hashable>: Codable, Hashable, Equatable {
  var light: Thing
  var dark: Thing

  func cs(_ cs: ColorScheme) -> Thing {
    switch cs {
    case .dark:
      self.dark
    case .light:
      self.light
    @unknown default:
      self.light
    }
  }
}

enum ThemeTone {
  case base, elevatedPage, elevatedRow
}

enum ThemeSurface {
  case window, sheet

  var page: ThemeTone {
    self == .sheet ? .elevatedPage : .base
  }

  var row: ThemeTone {
    self == .sheet ? .elevatedRow : .base
  }
}

extension ColorSchemes<ThemeColor> {
  func callAsFunction(_ tone: ThemeTone = .base) -> Color {
    color(tone)
  }

  func color(_ tone: ThemeTone = .base) -> Color {
    Color(uiColor: uiColor(tone))
  }

  func uiColor(_ tone: ThemeTone = .base) -> UIColor {
    let highContrast = highContrastPalette[self]
    let elevated = tone == .base ? dark : ThemeColor(hex: HexColor.elevated(dark.hex, tone), alpha: dark.alpha)
    return UIColor(light: light.uiColor(), dark: elevated.uiColor(), highContrastLight: highContrast?.light.uiColor(), highContrastDark: highContrast?.dark.uiColor())
  }
}
