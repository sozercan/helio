import SwiftUI

struct AboutPanel: View {
  let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
  let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
  @Environment(\.openURL) private var openURL
  @Environment(\.useTheme) private var theme
  var body: some View {
    List {
      Group {
        Section {
          HStack {
            AppMark(size: 44)

            VStack(alignment: .leading) {
              Text("Helio")
                .fontSize(20, .bold)
              HStack {
                Text("v" + (appVersion ?? "-1") + " Build \(build ?? "-1")")
              }
            }
          }

          Text("Helio is an open-source Reddit client. It saves your Recently Read list on this device.")

          WListButton {
            openURL(URL(string: "https://github.com/sozercan/helio")!)
          } label: {
            Label("View on GitHub", systemImage: "arrow.branch").foregroundStyle(Color.accentColor)
          }
        }

        Section("Privacy") {
          Label("No analytics or tracking", systemImage: "eye.slash.fill")
          Label("No ads or ad networks", systemImage: "xmark.shield.fill")
          Label("No third-party data collection", systemImage: "lock.shield.fill")
          Label("iCloud may sync which posts and comments you’ve read", systemImage: "icloud")
        }

        Section {
          Text("Helio is free and open source software. It builds on the open-source Winston app and its community.")
        }
      }
      .themedListSection()
    }
    .themedListBG(theme.lists.bg)
    .navigationTitle("About")
    .navigationBarTitleDisplayMode(.inline)
  }
}
