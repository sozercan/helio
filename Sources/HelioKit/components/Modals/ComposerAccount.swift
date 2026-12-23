import SwiftUI

struct ComposerAccount {
  let authorization: RedditCredential.AuthorizationID
  let name: String?

  init?(_ credential: RedditCredential?) {
    guard let authorization = credential?.authorizationID else { return nil }
    self.authorization = authorization
    name = credential?.userName
  }

  @MainActor static var selected: Self? {
    Self(RedditCredentialsManager.shared.selectedCredential)
  }

  @MainActor var currentCredential: RedditCredential? {
    let selected = RedditCredentialsManager.shared.selectedCredential
    return selected?.authorizationID == authorization ? selected : nil
  }

  static func draftKeyPrefix(for accountID: UUID) -> String {
    "account:\(accountID.uuidString):"
  }

  func draftKeys(for destination: String) -> [String] {
    let prefix = Self.draftKeyPrefix(for: authorization.credentialID)
    let pending = "\(prefix)grant:\(authorization.grantID.base64EncodedString()):\(destination)"
    guard let name, !name.isEmpty else { return [pending] }
    return ["\(prefix)user:\(name.lowercased()):\(destination)", pending]
  }

  @MainActor @ViewBuilder
  var label: some View {
    if let currentCredential {
      Label("u/\(currentCredential.userName ?? name ?? "…")", systemImage: "person.crop.circle")
        .font(.subheadline)
        .foregroundStyle(.secondary)
    } else {
      Text("Account changed. Reopen the editor to continue.")
        .foregroundStyle(.red)
    }
  }
}

extension View {
  func recoverLegacyDraft(isPresented: Binding<Bool>, recover: @escaping () -> Void) -> some View {
    alert("Recover an older draft?", isPresented: isPresented) {
      Button("Recover", action: recover)
      Button("Not Now", role: .cancel) {}
    } message: {
      Text("This draft was saved before account separation. Only recover it if it belongs to this account.")
    }
  }
}
