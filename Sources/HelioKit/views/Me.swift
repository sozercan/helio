import Defaults
import SwiftUI

struct Me: View {
  @State var router: Router
  @State private var profileState = ScreenState()
  @Environment(\.nav) private var nav
  @Environment(\.logOutConfirmation) private var logOut

  init(router: Router) {
    self._router = .init(initialValue: router)
  }

  var body: some View {
    let profile = RedditCredentialsManager.profile.user.map { DuoDestination(user: $0, state: profileState) }
    DuoTabStack(tab: .me, router: router, ownProfile: profile) {
      Group {
        if let user = RedditCredentialsManager.profile.user {
          VStack(spacing: 0) {
            if let suspension = RedditCredentialsManager.profile.suspensionMessage {
              Label(suspension, systemImage: "exclamationmark.octagon.fill")
                .font(.footnote)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.red)
            }
            UserView(user: user, isOwnProfile: true, state: profileState)
              .id("me-user-view-\(user.id)")
          }

        } else if RedditCredentialsManager.profile.state == .error {
          ContentUnavailableView {
            Label("Unable to load profile", systemImage: "person.crop.circle.badge.exclamationmark")
          } actions: {
            Button("Retry") { Task { await RedditCredentialsManager.profile.refresh() } }
          }
        } else {
          ProgressView()
            .progressViewStyle(.circular)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear {
              Task(priority: .userInitiated) {
                await RedditCredentialsManager.profile.refresh()
              }
            }
        }
      }
      .readableWidth()
      .toolbar {
        if ScreenAction.showsInNavigationBar, RedditCredentialsManager.shared.selectedCredential != nil {
          ToolbarItem(placement: .topBarLeading) { AccountSwitcherMenu() }
        }
      }
      .commandTarget(CommandTargets.Target(kind: .profile, place: .tab(.me), actions: [ScreenAction.switchAccount(addAccount: { [weak nav] in nav?.present(.editingCredential(.init())) }, logOut: { [weak logOut] in logOut?.ask($0) })].compactMap(\.self)))
      .attachViewControllerToRouter(tabID: .me)
    }
  }
}

struct AccountSwitcherMenu: View {
  @Environment(\.nav) private var nav
  @Environment(\.logOutConfirmation) private var logOut
  var body: some View {
    let manager = RedditCredentialsManager.shared
    let selected = manager.selectedCredential
    Menu {
      if manager.validCredentials.contains(where: { $0.id != selected?.id }) {
        Picker("Account", selection: Binding(
          get: { selected?.id },
          set: {
            if let id = $0 {
              Defaults[.GeneralDefSettings].redditCredentialSelectedID = id
            }
          },
        )) {
          ForEach(manager.validCredentials) { cred in
            Text(cred.userName ?? String(localized: "Account")).tag(Optional(cred.id))
          }
        }
      }
      Section {
        Button("Add Account", systemImage: "person.badge.plus") {
          nav.present(.editingCredential(.init()))
        }
      }
      if let selected {
        Section {
          Button(LogOutConfirmation.title(selected), systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
            logOut.ask(selected)
          }
        }
      }
    } label: {
      Label("Accounts", systemImage: "person.2.circle")
    }
  }
}
