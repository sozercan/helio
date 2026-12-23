import SwiftUI

struct ScreenAccount: Hashable, Sendable {
  let authorization: RedditCredential.AuthorizationID
  let user: RedditUser?

  init?(_ credential: RedditCredential?) {
    guard let authorization = credential?.authorizationID else { return nil }
    self.authorization = authorization
    user = credential?.user
  }

  var id: UUID {
    authorization.credentialID
  }

  @MainActor static var selected: Self? {
    Self(RedditCredentialsManager.shared.selectedCredential)
  }

  @MainActor var credential: RedditCredential? {
    credential(in: .shared)
  }

  @MainActor
  func credential(in manager: RedditCredentialsManager) -> RedditCredential? {
    guard let installed = manager.credentials.first(where: { $0.id == id }), let current = installed.authorizationID else { return nil }
    if current == authorization {
      return installed
    }
    guard let user, let installedUser = installed.user, user.isSame(as: installedUser) else { return nil }
    return installed
  }
}

extension EnvironmentValues {
  @Entry var screenAccount: ScreenAccount?
}

extension ScreenAccount {
  static func draftKeyPrefix(for accountID: UUID) -> String {
    "account:\(accountID.uuidString):"
  }

  func draftKeys(for destination: String) -> [String] {
    let prefix = Self.draftKeyPrefix(for: id)
    let pending = "\(prefix)grant:\(authorization.grantID.base64EncodedString()):\(destination)"
    guard let user else { return [pending] }
    return ["\(prefix)user:\(user.name.lowercased()):\(destination)", pending]
  }

  @MainActor @ViewBuilder
  var label: some View {
    if let credential {
      Label("u/\(credential.userName ?? user?.name ?? "…")", systemImage: "person.crop.circle")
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
