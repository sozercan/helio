import Defaults
import SwiftUI

struct CredentialsPanel: View {
  @Environment(\.nav) private var nav
  @Environment(\.useTheme) private var theme
  @Default(.syncsCredentials) private var syncsCredentials
  @State private var confirmsSyncOff = false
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
            nav.present(.editingCredential(.init()))
          }
          .id("Use an Existing API Key")
        }

        if manager.supportsCredentialSync {
          Section("iCloud") {
            Toggle("Sync credentials", isOn: Binding { syncsCredentials ?? true } set: { isOn in
              if isOn {
                manager.setCredentialSync(true)
              } else {
                confirmsSyncOff = true
              }
            })
            .id("Sync credentials")
            .confirmationDialog("Stop syncing credentials?", isPresented: $confirmsSyncOff, titleVisibility: .visible) {
              Button("Stop Syncing", role: .destructive) { manager.setCredentialSync(false) }
            } message: {
              Text("Your accounts stay on this device and are removed from iCloud. Your other devices lose the accounts they got through iCloud.")
            }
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
