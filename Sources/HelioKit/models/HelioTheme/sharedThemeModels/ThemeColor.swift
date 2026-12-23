import Foundation
import SwiftUI

final class ThemeColorsCache: @unchecked Sendable {
  static let shared = ThemeColorsCache()
  private let lock = NSLock()
  private var colors: [ThemeColor: Color] = [:]
  private var uiColors: [ThemeColor: UIColor] = [:]
  private init() {}

  func color(_ key: ThemeColor, make: () -> Color) -> Color {
    lock.withLock {
      if let color = colors[key] {
        return color
      }
      let color = make()
      colors[key] = color
      return color
    }
  }

  func uiColor(_ key: ThemeColor, make: () -> UIColor) -> UIColor {
    lock.withLock {
      if let uiColor = uiColors[key] {
        return uiColor
      }
      let uiColor = make()
      uiColors[key] = uiColor
      return uiColor
    }
  }
}

struct ThemeColor: Codable, Hashable, Equatable, Identifiable {
  var id: String {
    "\(self.hex)\(self.alpha)"
  }

  var hex: String
  var alpha: CGFloat = 1.0
  var highContrastHex: String?

  func strengthened(on surfaces: [String], minimum: Double) -> ThemeColor {
    ThemeColor(hex: hex, alpha: alpha, highContrastHex: HexColor.readable(hex, on: surfaces, minimum: minimum))
  }

  func keepingHighContrast(of base: ThemeColor) -> ThemeColor {
    let isBase = ThemeColor(hex: hex, alpha: alpha, highContrastHex: base.highContrastHex) == base
    return isBase && highContrastHex == nil ? base : self
  }

  func highContrastColor() -> UIColor? {
    highContrastHex.map { ThemeColor(hex: $0, alpha: alpha).uiColor() }
  }

  func color() -> Color {
    ThemeColorsCache.shared.color(self) { Color(uiColor: UIColor(hex: hex, alpha: alpha)) }
  }

  func uiColor() -> UIColor {
    ThemeColorsCache.shared.uiColor(self) { UIColor(hex: hex, alpha: Double(alpha)) }
  }
}
