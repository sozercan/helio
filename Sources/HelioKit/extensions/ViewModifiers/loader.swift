import SwiftUI

extension View {
  func loader(_ loading: Bool) -> some View {
    overlay {
      if loading {
        ProgressView()
          .frame(.screenSize)
          .ignoresSafeArea()
      }
    }
  }
}
