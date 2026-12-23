import SwiftUI

struct CredentialEditAdvancedMode: View {
  @Binding var draft: CredentialDraft

  @Environment(\.useTheme) private var theme
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) var openURL

  func renewAccessToken() async {
    let account = draft.account
    guard let authorization = account.authorizationID, let token = await account.getUpToDateToken(forceRenew: true) else { return }
    draft.renew(token, for: authorization)
  }

  var body: some View {
    let account = draft.account
    let credMeta = account.validationStatus.getMeta()

    ScrollView {
      VStack(spacing: 24) {
        AdvancedInstructions()

        NiceCredentialSectionExtra("Credentials", footer: "The Safari extension also works in this screen. It'll just fill it up for you.") {
          VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 16) {
              BigInput(l: "App ID", bg: .acceptablePrimary, t: Binding(get: {
                draft.app.id
              }, set: { draft.setApp(id: $0)
              }), placeholder: "Ex: aijsd78_UN4iuq8dm7m@mr")

              BigInput(l: "App Secret", bg: .acceptablePrimary, t: Binding(get: {
                draft.app.secret
              }, set: { draft.setApp(secret: $0)
              }), placeholder: "Ex: JS9amd9imaims98ajmsi-_000_md2")
            }
            .padding(.horizontal, 12)

            if account.validationStatus != .empty {
              EditCredWhatToDoBanner(draft: $draft, padding: EdgeInsets(top: 0, leading: 16, bottom: 2, trailing: 16), advanced: true)
            }
          }
          .padding(.vertical, 10)
          .padding(EdgeInsets(top: 10, leading: 0, bottom: 12, trailing: 0))
          .themedListRowLikeBG()
          .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        } trailing: {
          VStack {
            CredentialStatusMetaView(credMeta)
          }.animation(.spring, value: credMeta)
        }
        NiceCredentialSection("Tokens") {
          HStack {
            BigInfoCredential(label: "Refresh", value: account.refreshToken)
            BigInfoCredential(label: "Access", value: account.accessToken?.token, refresh: renewAccessToken)
          }.frame(height: 108)
        }
        Button {
          openURL(redditApiSettingsUrl)
        } label: {
          HStack(spacing: 0) {
            Image(.redditLogo)
              .resizable()
              .scaledToFit()
              .frame(height: 24)
            Text("Open Reddit API page")
          }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .trailing)
      }
      .padding(.top, 16)
      .padding(.horizontal, 16)
    }
    .animation(.spring, value: account.validationStatus)
    .themedListBG(theme.lists.bg)
    .navigationTitle("Advanced")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button("Save") {
          RedditCredentialsManager.shared.saveDraft(draft)
          dismiss()
        }
        .disabled(!draft.hasChanges)
      }
    }
    .onOpenURLWhenUnlocked { url in
      if let queryParams = url.queryParameters, let appID = queryParams["appID"], let appSecret = queryParams["appSecret"] {
        draft.setApp(id: appID, secret: appSecret)
      }
    }
  }
}
