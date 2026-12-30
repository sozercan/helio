import Foundation
import SwiftUI

private struct EnableSwipeAnywhereKey: EnvironmentKey {
  static let defaultValue = false
}

private struct IsInSidebarKey: EnvironmentKey {
  static let defaultValue = false
}

private struct ThemeSurfaceKey: EnvironmentKey {
  static let defaultValue = ThemeSurface.window
}

private struct CurrentThemeKey: EnvironmentKey {
  static let defaultValue = defaultTheme
}

private struct ContentWidthKey: EnvironmentKey {
  static let defaultValue: Double = .screenW
}

extension EnvironmentValues {
  var enableSwipeAnywhere: Bool {
    get { self[EnableSwipeAnywhereKey.self] }
    set { self[EnableSwipeAnywhereKey.self] = newValue }
  }

  var themeSurface: ThemeSurface {
    get { self[ThemeSurfaceKey.self] }
    set { self[ThemeSurfaceKey.self] = newValue }
  }

  var isInSidebar: Bool {
    get { self[IsInSidebarKey.self] }
    set { self[IsInSidebarKey.self] = newValue }
  }

  var contentWidth: Double {
    get { self[ContentWidthKey.self] }
    set { self[ContentWidthKey.self] = newValue }
  }

  var useTheme: HelioTheme {
    get { self[CurrentThemeKey.self] }
    set { self[CurrentThemeKey.self] = newValue }
  }
}
