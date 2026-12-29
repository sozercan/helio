import Defaults
import Foundation
import SwiftUI

@Observable
class InMemoryTheme {
  static let shared = InMemoryTheme()
  var currentTheme: HelioTheme = defaultTheme

  init() {
    ThemePreset.migrateRemovedPresets()
    self.currentTheme = Self.selected()
    Task {
      for await _ in Defaults.updates([.ThemesDefSettings, .darkBackground], initial: false) {
        let theme = Self.selected()
        if theme != self.currentTheme {
          self.currentTheme = theme
        }
      }
    }
  }

  private static func selected() -> HelioTheme {
    HelioTheme.selected(in: Defaults[.ThemesDefSettings], dark: Defaults[.darkBackground])
  }
}
