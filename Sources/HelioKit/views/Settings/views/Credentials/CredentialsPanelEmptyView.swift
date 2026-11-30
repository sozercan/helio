import Defaults
import SwiftUI

struct CredentialsPanelEmptyView: View {
  @Environment(\.nav) private var nav
  var body: some View {
    VStack(spacing: 20) {
      VStack(spacing: 16) {
        Image(systemName: "person.crop.circle.badge.questionmark")
          .fontSize(96)
          .foregroundStyle(.secondary)
        VStack(spacing: 4) {
          Text("Omg, no credentials!")
            .fontSize(24, .bold)
          Text("Sign in to start using Helio.").fontSize(16, .medium).opacity(0.75)
        }
      }

      VStack(spacing: 16) {
        Button("Sign in with Reddit", systemImage: "person.fill.badge.plus") {
          nav.present(.redditSignIn(nil))
        }
        .buttonStyle(.action)

        Button("I already have an API key", systemImage: "key.fill") {
          nav.present(.editingCredential(.init()))
        }
        .buttonStyle(.actionOutlined)

        Button(action: {
          Defaults[.GeneralDefSettings].onboardingState = .active
          nav.present(.onboarding)
        }, label: {
          Label {
            Text("Restart welcome tutorial")
          } icon: {
            Image(systemName: "sun.max.fill")
          }
        })
        .buttonStyle(.actionOutlined)
        .opacity(0.5)
      }
    }
    .compositingGroup()
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
