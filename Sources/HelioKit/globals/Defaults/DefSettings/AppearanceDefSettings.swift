import Defaults
import SwiftUI

enum AppColorScheme: String, Codable, CaseIterable, Defaults.Serializable {
  case system, light, dark

  var label: String {
    switch self {
    case .system: "System"
    case .light: "Light"
    case .dark: "Dark"
    }
  }

  var colorScheme: ColorScheme? {
    switch self {
    case .system: nil
    case .light: .light
    case .dark: .dark
    }
  }
}

struct AppearanceDefSettings: Equatable, Hashable, Codable, Defaults.Serializable {
  var disableAlphabetLettersSectionsInSubsList: Bool = false
  var colorScheme: AppColorScheme = .system

  func showsDarkBackground(themeID: ThemeID) -> Bool {
    colorScheme != .light && ThemePreset.with(themeID)?.followsDarkBackground == true
  }
}
