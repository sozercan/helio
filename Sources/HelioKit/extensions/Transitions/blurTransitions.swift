import Foundation
import SwiftUI

struct ScaleAndBlurEffect: ViewModifier {
  let isActive: Bool

  func body(content: Content) -> some View {
    content
      .scaleEffect(isActive ? 1 : 0.75)
      .opacity(isActive ? 1 : 0)
      .blur(radius: isActive ? 0 : 30)
      .zIndex(isActive ? 0 : -1)
  }
}

extension AnyTransition {
  static var scaleAndBlur: AnyTransition {
    .modifier(
      active: ScaleAndBlurEffect(isActive: false),
      identity: ScaleAndBlurEffect(isActive: true),
    )
  }
}
