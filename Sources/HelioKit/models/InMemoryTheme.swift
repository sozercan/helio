import Defaults
import Foundation
import SwiftUI

@Observable
class InMemoryTheme {
  static let shared = InMemoryTheme()
  var currentTheme: HelioTheme = defaultTheme
  var currTask: Task<Void, Never>?

  init() {
    ThemePreset.migrateRemovedPresets()
    self.currentTheme = Self.selected()
    self.currTask = Task {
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

  deinit {
    currTask?.cancel()
  }
}
