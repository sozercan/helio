import SwiftUI

extension ImageResource {
  static let discordLogo = ImageResource(name: "discordLogo", bundle: .main)
  static let loader = ImageResource(name: "loader", bundle: .main)
  static let redditLogo = ImageResource(name: "redditLogo", bundle: .main)
}

extension ColorResource {
  static let acceptablePrimary = ColorResource(name: "acceptablePrimary", bundle: .main)
  static let primaryInverted = ColorResource(name: "primaryInverted", bundle: .main)
}

extension Color {
  static var acceptablePrimary: Color {
    Color(.acceptablePrimary)
  }
}
