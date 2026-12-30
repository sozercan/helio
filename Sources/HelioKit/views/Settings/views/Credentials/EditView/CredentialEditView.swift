import SwiftUI

struct CredentialEditView: View {
  @Binding var draft: CredentialDraft
  @Binding var navPath: [CredentialEditStack.Mode]

  @Environment(\.useTheme) private var theme
  @Environment(\.colorScheme) private var cs
  @Environment(\.dismiss) private var dismiss

  var creating: Bool {
    !draft.original.isInKeychain()
  }

  func showBtns() -> some View {
    VStack(spacing: creating ? 16 : 14) {
      BigCredBtn(nav: $navPath, img: { AppMark(size: 52) }, title: draft.account.isWebSession ? "Sign in again" : "Sign in with Reddit", description: "Sign in on Reddit's website. No API key needed.", page: .webLogin, recommended: true)

      Text("Or use an API key you already have")
        .fontSize(15, .semibold)
        .opacity(0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)

      BigCredBtn(nav: $navPath, img: { Image(systemName: "key.fill").fontSize(40, .semibold).foregroundStyle(Color.accentColor) }, title: !creating ? "Guided replace" : "Guided mode", description: creating ? "A guided walkthrough to generate or select a credential." : "A guided walkthrough to replace this credential by another.", page: .assistant)
      BigCredBtn(nav: $navPath, img: { Image(systemName: "gear").fontSize(44, .semibold).foregroundStyle(Color.accentColor) }, title: !creating ? "Advanced settings" : "Advanced mode", description: creating ? "Manually enter your credentials and get nerd info." : "Manually edit your credentials and get nerd info.", page: .advanced)
    }
    .frame(maxWidth: .infinity)
  }

  var body: some View {
    let account = draft.account
    let accentColor = theme.general.accentColor.cs(cs).color()

    Group {
      if creating {
        VStack(spacing: 32) {
          VStack(spacing: 16) {
            BetterLottieView("keys", size: 120, color: accentColor)

            VStack(spacing: 4) {
              Text("Create Credential").fontSize(32, .bold)
              Text("Sign in with your Reddit account. An API key you already have works too.")
            }
          }

          showBtns()
        }
        .padding(.top, 48)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: 24) {
            EditCredentialProfile(pictureURL: account.profilePicture, username: account.userName ?? "New credential", statusInfo: account.validationStatus.getMeta())

            EditCredWhatToDoBanner(draft: $draft)

            VStack(alignment: .leading, spacing: 10) {
              Text("What else can you do").fontSize(21, .semibold)
              showBtns()
            }
          }
          .animation(.spring, value: account.validationStatus)
          .padding(.all, 16)
        }
      }
    }
    .themedListBG(theme.lists.bg)
    .toolbar {
      ToolbarItem(placement: .topBarLeading) { Button("Cancel", role: .destructive) { dismiss() } }
      ToolbarItem(placement: .topBarTrailing) { Button("Save") { RedditCredentialsManager.shared.saveDraft(draft)
        dismiss()
      }.disabled(!draft.hasChanges) }
    }
    .multilineTextAlignment(.center)
    .navigationTitle(creating ? "New credential" : "Edit credential")
    .navigationBarTitleDisplayMode(.inline)
  }
}
