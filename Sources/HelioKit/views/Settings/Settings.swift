import Defaults
import SwiftUI
import WhatsNewKit

struct Settings: View {
  @State var router: Router
  @Environment(\.openURL) private var openURL
  @Environment(\.useTheme) private var selectedTheme
  @State private var presentingWhatsNew: Bool = false

  init(router: Router) {
    self._router = .init(initialValue: router)
  }

  var body: some View {
    NavigationStack(path: $router.fullPath) {
      List {
        Group {
          Section {
            WSNavigationLink(.setting(.general), String(localized: "General"), icon: "gear")
            WSNavigationLink(.setting(.behavior), String(localized: "Behavior"), icon: "arrow.triangle.turn.up.right.diamond.fill")
            WSNavigationLink(.setting(.appearance), String(localized: "Appearance"), icon: "theatermask.and.paintbrush.fill")
            WSNavigationLink(.setting(.credentials), String(localized: "Credentials"), icon: "key.horizontal.fill")
            WSNavigationLink(.setting(.webExtensions), String(localized: "Extensions"), icon: "puzzlepiece.extension.fill")
          }

          Section {
            WSNavigationLink(.setting(.faq), String(localized: "FAQ"), icon: "exclamationmark.questionmark")
            WSNavigationLink(.setting(.about), String(localized: "About"), icon: "cup.and.saucer.fill")
            WSListButton(String(localized: "What’s New"), icon: "star") {
              presentingWhatsNew.toggle()
            }
            .disabled(getCurrentChangelog().isEmpty)

            WSListButton(String(localized: "Report a Bug"), icon: "ladybug.fill") {
              openURL(URL(string: "https://github.com/sozercan/helio/issues")!)
            }
          }
        }
      }
      .themedListSection()
      .sheet(isPresented: $presentingWhatsNew) {
        if let isNew = getCurrentChangelog().first {
          WhatsNewView(whatsNew: isNew)
        }
      }
      .themedListBG(selectedTheme.lists.bg)
      .scrollContentBackground(.hidden)
      .navigationTitle("Settings")
      .readableWidth()
      .attachViewControllerToRouter(tabID: .settings)
      .injectInTabDestinations()
      #if targetEnvironment(macCatalyst)
        .navigationBarTitleDisplayMode(.inline)
      #endif
    }
  }
}
