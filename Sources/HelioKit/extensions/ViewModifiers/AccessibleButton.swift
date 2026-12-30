import SwiftUI

extension View {
  func accessibleButton(_ action: @escaping () -> Void) -> some View {
    accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isButton)
      .accessibilityAction { action() }
  }
}
