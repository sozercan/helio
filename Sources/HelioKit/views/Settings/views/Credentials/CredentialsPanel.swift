import Defaults
import SwiftUI

struct CredentialsPanel: View {
  @Environment(\.nav) private var nav
  @Environment(\.useTheme) private var theme
  @Default(.syncsCredentials) private var syncsCredentials
  private let manager = RedditCredentialsManager.shared

  var body: some View {
    List {
      Group {
        if !manager.credentials.isEmpty {
          Section {
            ForEach(manager.credentials) { credential in
              CredentialPanelItem(cred: credential, inUse: credential.id == manager.selectedCredential?.id)
            }
          } footer: {
            Text("To switch accounts, hold the \"me\" (or your username) tab pressed in the bottom bar.")
          }
        }

        Section("Reddit") {
          Button("Sign in with Reddit", systemImage: "person.fill.badge.plus") {
            nav.present(.redditSignIn(nil))
          }
          .id("Sign in with Reddit")
          Button("Use an Existing API Key", systemImage: "key") {
            nav.present(.editingCredential(CredentialDraft()))
          }
          .id("Use an Existing API Key")
        }

        if manager.supportsCredentialSync {
          Section("iCloud") {
            Toggle("Sync credentials", isOn: Binding { syncsCredentials ?? true } set: { manager.setCredentialSync($0) })
              .id("Sync credentials")
          }
        }

        if manager.credentials.isEmpty {
          Section {
            Button("Show welcome screen", systemImage: "sun.max") {
              Defaults[.GeneralDefSettings].onboardingState = .active
              nav.present(.onboarding)
            }
          }
        }
      }
      .themedListSection()
    }
    .themedListBG(theme.lists.bg)
    .navigationTitle("Accounts")
    .navigationBarTitleDisplayMode(.inline)
  }
}
