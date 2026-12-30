import Foundation
import SwiftUI

struct ThemedListRowLikeBGModifier: ViewModifier {
  var disableBG = false
  var pressed = false

  @Environment(\.useTheme) private var theme

  func body(content: Content) -> some View {
    content
      .frame(maxWidth: .infinity, minHeight: 45, alignment: .leading)
      .background(disableBG ? nil : ThemedForegroundBG(theme: theme.lists.foreground, pressed: pressed))
  }
}

extension View {
  func themedListRowLikeBG(disableBG: Bool = false, pressed: Bool = false) -> some View {
    self.modifier(ThemedListRowLikeBGModifier(disableBG: disableBG, pressed: pressed))
  }
}

private struct HairlineRowSeparator: ViewModifier {
  var leading: CGFloat
  @Environment(\.useTheme) private var theme

  func body(content: Content) -> some View {
    content.overlay(alignment: .bottom) {
      theme.lists.dividersColors()
        .frame(height: 0.5)
        .padding(.leading, leading)
        .allowsHitTesting(false)
    }
  }
}

extension View {
  func hairlineRowSeparator(leading: CGFloat = 16) -> some View {
    modifier(HairlineRowSeparator(leading: leading))
  }
}
