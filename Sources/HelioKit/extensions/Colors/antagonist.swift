import SwiftUI

extension Color {
  func antagonist() -> Color {
    brightness() > 0.7 ? .black : .white
  }
}
