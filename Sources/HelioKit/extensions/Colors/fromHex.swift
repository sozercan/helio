import Foundation
import SwiftUI
import UIKit

extension UIColor {
  convenience init(hex: String, alpha: Double = 1) {
    let channels = HexColor.channels(hex)
    self.init(red: channels[0], green: channels[1], blue: channels[2], alpha: channels.count == 4 ? channels[3] : alpha)
  }
}

extension UIColor {
  var alpha: CGFloat {
    var alpha: CGFloat = 0
    getRed(nil, green: nil, blue: nil, alpha: &alpha)
    return alpha
  }
}

extension Color {
  static func hex(_ h: String) -> Color {
    var hex = h
    if h.hasPrefix("#") {
      hex.removeFirst(1)
    }
    return Color(UIColor(hex: hex))
  }

  var alpha: CGFloat {
    UIColor(self).alpha
  }

  var hex: String {
    let uiColor = UIColor(self)
    var red: CGFloat = 0
    var green: CGFloat = 0
    var blue: CGFloat = 0
    var alpha: CGFloat = 0
    guard uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
      return "000000"
    }
    let rgb = Int(red * 255) << 16 | Int(green * 255) << 8 | Int(blue * 255) << 0
    return String(format: "%06x", rgb)
  }
}
