import SwiftUI
import WhatsNewKit

struct HelpPanel: View {
  @Environment(\.nav) private var nav
  @Environment(\.openURL) private var openURL
  @Environment(\.useTheme) private var theme
  @State private var presentingWhatsNew = false
  @State private var exportingDiagnostics = false
  @State private var diagnosticsError: String?

  var body: some View {
    List {
      Group {
        Section("Helio") {
          WSNavigationLink(.setting(.about), String(localized: "About Helio"), icon: "info.circle")
          if !getCurrentChangelog().isEmpty {
            WSListButton(String(localized: "What’s New"), icon: "sparkles") {
              presentingWhatsNew = true
            }
          }
        }
        Section("Help") {
          WSNavigationLink(.setting(.faq), String(localized: "FAQ"), icon: "questionmark.circle")
          WSListButton(String(localized: "Report a Bug"), icon: "ladybug") {
            openURL(URL(string: "https://github.com/sozercan/helio/issues")!)
          }
          .id("Report a Bug")
          WListButton {
            exportRedactedDiagnostics()
          } label: {
            HStack {
              Label("Export Redacted Diagnostics", systemImage: "doc.text.magnifyingglass")
              if exportingDiagnostics {
                Spacer()
                ProgressView()
              }
            }
          }
          .id("Export Redacted Diagnostics")
          .disabled(exportingDiagnostics)
        }
      }
      .themedListSection()
    }
    .themedListBG(theme.lists.bg)
    .sheet(isPresented: $presentingWhatsNew) {
      if let isNew = getCurrentChangelog().first {
        WhatsNewView(whatsNew: isNew)
      }
    }
    .alert("Diagnostics", isPresented: Binding(get: { diagnosticsError != nil }, set: {
      if !$0 {
        diagnosticsError = nil
      }
    })) {
      Button("OK") {}
    } message: {
      Text(diagnosticsError ?? "")
    }
    .navigationTitle("Help & About")
    .navigationBarTitleDisplayMode(.inline)
  }

  private func exportRedactedDiagnostics() {
    exportingDiagnostics = true
    let window = nav.window
    Task {
      let result: Result<URL, Error> = await Task.detached(priority: .userInitiated) {
        Result { try DiagnosticLogRedactor.exportRedactedLogFile() }
      }.value
      await MainActor.run {
        exportingDiagnostics = false
        switch result {
        case let .success(url):
          ShareUtils.shareFile(url, in: window, deleteOnComplete: true)
        case let .failure(error):
          diagnosticsError = error.localizedDescription
        }
      }
    }
  }
}
