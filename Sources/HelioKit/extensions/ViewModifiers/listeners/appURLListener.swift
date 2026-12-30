import SwiftUI

extension View {
  func appURLListener() -> some View {
    modifier(AppURLListener())
  }
}

private struct AppURLListener: ViewModifier {
  @Environment(\.nav) private var nav
  @Environment(\.globalLoaderStart) private var globalLoaderStart
  @Environment(\.globalLoaderDismiss) private var globalLoaderDismiss
  @State private var importedTheme = false

  func body(content: Content) -> some View {
    content
      .alert("Success!", isPresented: $importedTheme) {
        Button("Nice!", role: .cancel) {
          importedTheme = false
        }
      } message: {
        Text("The theme was imported successfully. Enable it in \"Themes\" section in the Settings tab.")
      }
      .onOpenURLWhenUnlocked { url in
        nav.cancelPendingShareLinkResolution()
        guard let link = AppURL(url) else { return }
        if case let .themeFile(file) = link {
          globalLoaderStart(String(localized: "Importing…"))
          importedTheme = importTheme(at: file)
          globalLoaderDismiss()
        } else {
          withAnimation { nav.openIncoming(link) }
        }
      }
      .onDisappear {
        nav.cancelPendingShareLinkResolution()
      }
  }
}
