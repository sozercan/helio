import Foundation
import SwiftUI

extension UIColor {
  var brightness: Double {
    var r: CGFloat = 0
    var g: CGFloat = 0
    var b: CGFloat = 0
    var a: CGFloat = 0
    self.getRed(&r, green: &g, blue: &b, alpha: &a)
    return Double(0.299 * r + 0.587 * g + 0.114 * b)
  }
}

extension Color {
  func brightness() -> Double {
    UIColor(self).brightness
  }
}
