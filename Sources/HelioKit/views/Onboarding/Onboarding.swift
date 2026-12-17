import Defaults
import SwiftUI

struct Onboarding: View {
  @Environment(\.nav) private var nav
  @State private var confirmingDismissal = false

  var body: some View {
    ScrollView {
      VStack(spacing: 24) {
        AppMark(size: 112)
          .accessibilityHidden(true)
        Text("Welcome to Helio")
          .font(.largeTitle.bold())
        Text("Browse Reddit without ads or analytics.")
          .font(.headline)
        Text("Sign in on Reddit’s website. Your reading history stays on this device.")
          .foregroundStyle(.secondary)

        Button("Sign in with Reddit") {
          nav.present(.redditSignIn(nil))
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)

        Button("I already have an API key") {
          nav.present(.editingCredential(.init()))
        }
      }
      .multilineTextAlignment(.center)
      .padding(32)
      .padding(.top, 24)
      .frame(maxWidth: .infinity)
    }
    .defaultScrollAnchor(.center, for: .alignment)
    .closeSheetBtn { confirmingDismissal = true }
    .alert("Close welcome screen?", isPresented: $confirmingDismissal) {
      Button("Yes", role: .destructive) {
        Defaults[.GeneralDefSettings].onboardingState = .dismissed
        nav.present(nil)
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("You can sign in later in Settings.")
    }
  }
}
