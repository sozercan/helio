import SwiftUI

@MainActor @Observable
final class MultiEditorSession {
  var names: [String] = []
  var loadedNames = false
  var adding = false
  var newName = ""
  var working = false
  var error: String?
  var account: ScreenAccount?
}

struct MultiInfoView: View {
  var multi: Multi
  @Bindable private var session: MultiEditorSession
  @Environment(\.nav) private var nav
  @Environment(\.navPlace) private var place
  @Environment(\.readingPane) private var pane
  @Environment(\.useTheme) private var theme
  @Environment(\.dismiss) private var dismiss
  @Environment(\.screenAccount) private var screenAccount

  init(multi: Multi, state: ScreenState) {
    self.multi = multi
    session = state.keep { MultiEditorSession() }.model
  }

  private var credential: RedditCredential? {
    session.account?.credential
  }

  private var path: String {
    multi.data?.path ?? ""
  }

  var body: some View {
    List {
      Section {
        ForEach(session.names, id: \.self) { name in
          if pane == .details {
            let sub = Subreddit(name: name)
            let selected = nav[place.tab].paneDetails.first?.route == .feed(sub.feed)
            Button {
              nav.to(.feed(sub), from: place)
            } label: {
              HStack {
                Text("r/\(name)")
                Spacer()
                if selected {
                  Image(systemName: "checkmark")
                }
              }.contentShape(Rectangle())
            }
            .accessibilityAddTraits(selected ? .isSelected : [])
          } else {
            Text("r/\(name)")
          }
        }
        .onDelete { offsets in
          let removed = offsets.map { session.names[$0] }
          Task { await remove(removed) }
        }
        Button("Add Subreddit", systemImage: "plus") {
          session.newName = ""
          session.adding = true
        }
      } footer: {
        if let error = session.error {
          Text(error).foregroundStyle(.red)
        }
      }
      .themedListSection()

      Section {
        Button("Delete Multireddit", systemImage: "trash", role: .destructive) {
          Task {
            guard let credential else { return }
            session.working = true
            defer { session.working = false }
            if await RedditAPI.shared.deleteMulti(path: path, account: credential) {
              await resync(credential)
              dismiss()
            } else {
              session.error = String(localized: "Couldn't delete the multireddit. Try again.")
            }
          }
        }
      }
      .themedListSection()
    }
    .themedListBG(theme.lists.bg)
    .disabled(session.working)
    .navigationTitle(multi.data?.display_name ?? String(localized: "Multireddit"))
    .alert("Add a subreddit", isPresented: $session.adding) {
      TextField("Subreddit", text: $session.newName)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
      Button("Add") { Task { await add(session.newName) } }
      Button("Cancel", role: .cancel) {}
    }
    .onChange(of: screenAccount?.id) { _, id in
      if let account = session.account, account.id != id {
        dismiss()
      }
    }
    .onAppear {
      if !session.loadedNames {
        session.loadedNames = true
        session.account = screenAccount
        session.names = multi.data?.subreddits?.map { $0.data?.display_name ?? $0.name }.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending } ?? []
      }
    }
  }

  private func add(_ name: String) async {
    guard let cleaned = SubredditName(name), !session.names.contains(where: { SubredditName($0) == cleaned }), let credential else { return }
    session.working = true
    defer { session.working = false }
    if await RedditAPI.shared.addSubreddit(cleaned.name, toMulti: path, account: credential) {
      session.error = nil
      session.names.append(cleaned.name)
      await resync(credential)
    } else {
      session.error = String(localized: "Couldn't add r/\(cleaned.name). Check the name and try again.")
    }
  }

  private func remove(_ removed: [String]) async {
    guard let credential else { return }
    session.working = true
    defer { session.working = false }
    session.error = nil
    for name in removed {
      if await RedditAPI.shared.removeSubreddit(name, fromMulti: path, account: credential) {
        session.names.removeAll { $0 == name }
        let router = nav[place.tab]
        if router.paneRootPath.last?.route == .multiInfo(multi.identity), router.paneDetails.first?.route == .feed(Feed(named: name)) {
          router.paneDetails = []
        }
      } else {
        session.error = String(localized: "Couldn't remove r/\(name). Try again.")
      }
    }
    await resync(credential)
  }

  private func resync(_ credential: RedditCredential) async {
    if await !RedditAPI.shared.fetchMyMultis(account: credential), session.error == nil {
      session.error = String(localized: "Saved on Reddit, but the list here couldn't refresh. Pull to refresh the subreddit list to update it.")
    }
  }
}

struct NewMultiToolbarButton: View {
  var action: () -> Void

  var body: some View {
    Button("New Multireddit", systemImage: "rectangle.stack.badge.plus", action: action)
      .labelStyle(.iconOnly)
      .help("New Multireddit")
  }
}

private struct NewMultiAlerts: ViewModifier {
  @Binding var naming: Bool
  @State private var name = ""
  @State private var failed = false
  @State private var failureMessage = ""
  @State private var refreshFailed = false
  @State private var creating = false
  @Environment(\.screenAccount) private var account

  func body(content: Content) -> some View {
    content
      .alert("New multireddit", isPresented: $naming) {
        TextField("Name", text: $name)
        Button("Create") {
          let display = name
          creating = true
          Task {
            defer { creating = false }
            guard let credential = account?.credential, let owner = credential.userName else {
              fail(.failed)
              return
            }
            let result = await RedditAPI.shared.createMulti(named: display, owner: owner, account: credential)
            guard result == .created else {
              fail(result)
              return
            }
            if name == display {
              name = ""
            }
            if await !RedditAPI.shared.fetchMyMultis(account: credential) {
              refreshFailed = true
            }
          }
        }
        .disabled(creating)
        Button("Cancel", role: .cancel) {}
      }
      .alert("Multireddit created", isPresented: $refreshFailed) {
        Button("OK", role: .cancel) {}
      } message: {
        Text("It was created on Reddit, but the list here couldn't refresh. Pull to refresh the subreddit list to see it.")
      }
      .alert("Couldn't create the multireddit", isPresented: $failed) {
        Button("Try Again") { naming = true }
        Button("Cancel", role: .cancel) { name = "" }
      } message: {
        Text(failureMessage)
      }
  }

  private func fail(_ result: RedditAPI.CreateMultiResult) {
    failureMessage = result == .alreadyExists
      ? String(localized: "You already have a multireddit with that name. Choose another name.")
      : String(localized: "Names can use only letters, numbers and underscores. If the name is fine, check your connection and try again.")
    failed = true
  }
}

extension View {
  func newMultiAlerts(isPresented: Binding<Bool>) -> some View {
    modifier(NewMultiAlerts(naming: isPresented))
  }
}
