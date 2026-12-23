import Foundation
import SwiftUI

struct NewCredentialListenerModifier: ViewModifier {
  @Environment(\.nav) private var nav
  func body(content: Content) -> some View {
    content
      .onOpenURLWhenUnlocked { url in
        if case .editingCredential = nav.presentingSheet {} else if let queryParams = url.queryParameters, let appID = queryParams["appID"], let appSecret = queryParams["appSecret"] {
          if var foundCred = RedditCredentialsManager.shared.credentials.first(where: { $0.apiAppID == appID }) {
            foundCred.apiAppSecret = appSecret
            nav.present(.editingCredential(foundCred))
          } else {
            nav.present(.editingCredential(.init(apiAppID: appID, apiAppSecret: appSecret)))
          }
        }
      }
  }
}

extension View {
  func newCredentialListener() -> some View {
    self.modifier(NewCredentialListenerModifier())
  }
}
