import Foundation
import SwiftUI

struct NewCredentialListenerModifier: ViewModifier {
  @Environment(\.nav) private var nav
  func body(content: Content) -> some View {
    content
      .onOpenURLWhenUnlocked { url in
        if case .editingCredential = nav.presentingSheet {} else if let queryParams = url.queryParameters, let appID = queryParams["appID"], let appSecret = queryParams["appSecret"] {
          let account = RedditCredentialsManager.shared.account(forAPIApp: appID)
          nav.present(.editingCredential(CredentialDraft(account ?? RedditCredential(), app: .init(id: appID, secret: appSecret))))
        }
      }
  }
}

extension View {
  func newCredentialListener() -> some View {
    self.modifier(NewCredentialListenerModifier())
  }
}
