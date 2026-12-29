import AuthenticationServices
import SwiftUI

struct EditCredWhatToDoBannerBody: View, Equatable {
  static func == (lhs: EditCredWhatToDoBannerBody, rhs: EditCredWhatToDoBannerBody) -> Bool {
    lhs.status == rhs.status && lhs.completionStatus == rhs.completionStatus && lhs.webSession == rhs.webSession
  }

  var status: RedditCredential.CredentialValidationState
  var advanced: Bool
  var webSession = false
  var authorize: () -> Void
  @Binding var completionStatus: EditCredWhatToDoBanner.BannerStatus
  @Environment(\.colorScheme) private var cs

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      switch status {
      case .invalid:
        VStack(alignment: .leading, spacing: 4) {
          Text("Something's wrong with the credentials for this account.")
          if advanced {
            Text("We recommend you to use another key.")
          } else {
            Text("We recommend you to use another key using the \"**Guided replace**\" button below, but you can do it manually by tapping the \"**Advanced settings**\" if you want.")
          }
        }.opacity(0.8)
      case .maybeValid where webSession, .valid where webSession:
        Text("Reddit signed this account out. Tap \"**Sign in again**\" below to keep using it.").opacity(0.8)
      case .maybeValid, .valid:
        VStack(alignment: .leading, spacing: 12) {
          Text("The credentials seem to be valid, but we need you to authorize the credentials to access your account *(yeah, it sounds redundand, sorry)*.").opacity(0.8)
          PressableButton(animation: .easeOut(duration: 0.2)) {
            switch completionStatus {
            case .fetchError, .wrongUrl, .waitingForCallback: withAnimation(.spring) { completionStatus = .onHold }
            case .success: break
            case .onHold:
              withAnimation(.spring) { completionStatus = .waitingForCallback }
              authorize()
            }
          } label: { pressed in
            HStack(spacing: 4) {
              Group {
                switch completionStatus {
                case .onHold:
                  Image(systemName: "arrowshape.right.fill")
                  Text("Authorize")
                case .success:
                  BetterLottieView("party-appear", size: 19, initialDelay: 0, color: .white)
                  Text("Success!")
                case .waitingForCallback:
                  ProgressView()
                  Text("Cancel")
                case .wrongUrl, .fetchError:
                  BetterLottieView("error", size: 19, initialDelay: 0.2, color: .white)
                  Text("Something went wrong")
                }
              }
              .transition(.scaleAndBlur)
            }
            .fontSize(16, .semibold)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(RR(12, completionStatus == .onHold ? .blue : completionStatus == .success ? .green : completionStatus == .waitingForCallback ? .gray : .pink))
            .foregroundStyle(completionStatus == .waitingForCallback ? Color.primary : (completionStatus == .success || completionStatus == .onHold) ? Color.white : Color.pink)
            .brightness(!pressed ? 0 : cs == .dark ? 0.05 : -0.05)
          }
        }
      case .empty, .authorized: EmptyView()
      }

      Group {
        switch completionStatus {
        case .onHold, .success: EmptyView()
        case .waitingForCallback: Text("If it's taking too long, tap cancel and try again.")
        case .wrongUrl: Text("Something wrong with the information we received from Reddit. Please tap the error button and try again.")
        case .fetchError: Text("The authorization flow didn't work. Please tap the error button and try again or use another credential.")
        }
      }
      .opacity(0.65)
      .fontSize(14)
      .transition(.scaleAndBlur)
      .id("details-what-to-do-\(completionStatus.rawValue)")
    }
    .fontSize(15)
    .animation(.spring, value: completionStatus)
  }
}

struct EditCredWhatToDoBanner: View, Equatable {
  static func == (lhs: EditCredWhatToDoBanner, rhs: EditCredWhatToDoBanner) -> Bool {
    lhs.draft.account.validationStatus != rhs.draft.account.validationStatus
  }

  @Binding var draft: CredentialDraft
  var padding: EdgeInsets = .init(top: 12, leading: 16, bottom: 14, trailing: 16)
  var advanced = false

  @Environment(\.webAuthenticationSession) private var webAuthenticationSession
  @State private var completionStatus: BannerStatus = .onHold
  @State private var statusBeforeSuccess: RedditCredential.CredentialValidationState?

  enum BannerStatus: String { case fetchError, wrongUrl, success, waitingForCallback, onHold }

  func authorize() {
    Task {
      let app = draft.app
      let result = await RedditAPI.shared.authorize(appID: app.id, using: webAuthenticationSession)
      guard completionStatus == .waitingForCallback else { return }
      switch result {
      case .cancelled:
        withAnimation(.spring) { completionStatus = .onHold }
      case .failed:
        withAnimation(.spring) { completionStatus = .wrongUrl }
      case let .code(authCode):
        let account = await RedditAPI.shared.signIn(app: app, id: draft.id, authCode: authCode)
        guard let account else {
          withAnimation(.spring) { completionStatus = .fetchError }
          return
        }
        withAnimation(.spring) {
          statusBeforeSuccess = draft.account.validationStatus
          completionStatus = .success
          draft.authorize(account)
        }
        doThisAfter(2) {
          withAnimation { statusBeforeSuccess = nil }
        }
      }
    }
  }

  var body: some View {
    let account = draft.account
    let status = statusBeforeSuccess ?? account.validationStatus
    let statusMeta = status.getMeta()
    if status != .authorized {
      VStack(alignment: .leading, spacing: 8) {
        HStack {
          Image(systemName: "questionmark.circle.fill")
          Text("What to do now?")
        }
        .fontSize(20, .semibold)
        .padding(EdgeInsets(top: padding.top, leading: padding.leading, bottom: 0, trailing: padding.trailing))

        Divider()

        EditCredWhatToDoBannerBody(status: status, advanced: advanced, webSession: account.isWebSession, authorize: authorize, completionStatus: $completionStatus).equatable()
          .transition(.identity)
          .id(statusMeta.label)
          .padding(EdgeInsets(top: 0, leading: padding.leading, bottom: padding.bottom, trailing: padding.trailing))
      }
      .frame(maxWidth: .infinity)
      .themedListRowLikeBG()
      .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
      .zIndex(completionStatus == .success ? -1 : 0)
      .multilineTextAlignment(.leading)
    }
  }
}
