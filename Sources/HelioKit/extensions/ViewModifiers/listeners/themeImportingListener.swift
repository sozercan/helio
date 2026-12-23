import Defaults
import Foundation
import SwiftUI

struct ThemeImportingListenerModifier: ViewModifier {
  @State private var alert = false
  @Environment(\.globalLoaderStart) private var globalLoaderStart
  @Environment(\.globalLoaderDismiss) private var globalLoaderDismiss
  func body(content: Content) -> some View {
    content
      .alert("Success!", isPresented: $alert) {
        Button("Nice!", role: .cancel) {
          alert = false
        }
      } message: {
        Text("The theme was imported successfully. Enable it in \"Themes\" section in the Settings tab.")
      }
      .onOpenURLWhenUnlocked { url in
        if url.absoluteString.hasSuffix(".helio") || url.absoluteString.hasSuffix(".zip") {
          globalLoaderStart("Importing...")
          let result = importTheme(at: url)
          globalLoaderDismiss()
          if result {
            alert = true
          }
        }
      }
  }
}

extension View {
  func themeImportingListener() -> some View {
    self.modifier(ThemeImportingListenerModifier())
  }
}
