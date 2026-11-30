import Defaults
import SwiftUI

struct MultiInfoView: View {
  var multi: Multi

  @Environment(\.useTheme) private var theme
  @Environment(\.dismiss) private var dismiss
  @State private var names: [String] = []
  @State private var loadedNames = false
  @State private var adding = false
  @State private var newName = ""
  @State private var working = false
  @State private var error: String?
  @State private var credentialID: UUID?
  @Default(.GeneralDefSettings) private var generalDefSettings

  private var credential: RedditCredential? {
    credentialID.flatMap(RedditCredentialsManager.getById)
  }

  private var path: String {
    multi.data?.path ?? ""
  }

  var body: some View {
    List {
      Section {
        ForEach(names, id: \.self) { name in
          Text("r/\(name)")
        }
        .onDelete { offsets in
          let removed = offsets.map { names[$0] }
          Task { await remove(removed) }
        }
        Button("Add Subreddit", systemImage: "plus") {
          newName = ""
          adding = true
        }
      } footer: {
        if let error {
          Text(error).foregroundStyle(.red)
        }
      }
      .themedListSection()

      Section {
        Button("Delete Multireddit", systemImage: "trash", role: .destructive) {
          Task {
            guard let credential else { return }
            working = true
            defer { working = false }
            if await RedditAPI.shared.deleteMulti(path: path, altCredential: credential) {
              await resync(credential)
              dismiss()
            } else {
              error = String(localized: "Couldn't delete the multireddit. Try again.")
            }
          }
        }
      }
      .themedListSection()
    }
    .themedListBG(theme.lists.bg)
    .disabled(working)
    .navigationTitle(multi.data?.display_name ?? String(localized: "Multireddit"))
    .alert("Add a subreddit", isPresented: $adding) {
      TextField("Subreddit", text: $newName)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
      Button("Add") { Task { await add(newName) } }
      Button("Cancel", role: .cancel) {}
    }
    .onChange(of: RedditCredentialsManager.shared.selectedCredential(id: generalDefSettings.redditCredentialSelectedID)?.id) { _, id in
      if let credentialID, credentialID != id {
        dismiss()
      }
    }
    .onAppear {
      if !loadedNames {
        loadedNames = true
        credentialID = RedditCredentialsManager.shared.selectedCredential(id: generalDefSettings.redditCredentialSelectedID)?.id
        names = multi.data?.subreddits?.map { $0.data?.display_name ?? $0.name }.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending } ?? []
      }
    }
  }

  private func add(_ name: String) async {
    let cleaned = UserCollectionsStore.cleanedSubredditName(name)
    guard !cleaned.isEmpty, !names.contains(where: { $0.caseInsensitiveCompare(cleaned) == .orderedSame }), let credential else { return }
    working = true
    defer { working = false }
    if await RedditAPI.shared.addSubreddit(cleaned, toMulti: path, altCredential: credential) {
      error = nil
      names.append(cleaned)
      await resync(credential)
    } else {
      error = String(localized: "Couldn't add r/\(cleaned). Check the name and try again.")
    }
  }

  private func remove(_ removed: [String]) async {
    guard let credential else { return }
    working = true
    defer { working = false }
    error = nil
    for name in removed {
      if await RedditAPI.shared.removeSubreddit(name, fromMulti: path, altCredential: credential) {
        names.removeAll { $0 == name }
      } else {
        error = String(localized: "Couldn't remove r/\(name). Try again.")
      }
    }
    await resync(credential)
  }

  private func resync(_ credential: RedditCredential) async {
    if await !RedditAPI.shared.fetchMyMultis(account: credential), error == nil {
      error = String(localized: "Saved on Reddit, but the list here couldn't refresh. Pull to refresh the subreddit list to update it.")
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

  func body(content: Content) -> some View {
    content
      .alert("New multireddit", isPresented: $naming) {
        TextField("Name", text: $name)
        Button("Create") {
          let display = name
          creating = true
          Task {
            defer { creating = false }
            guard let credential = RedditCredentialsManager.shared.selectedCredential, let owner = credential.userName else {
              fail(.failed)
              return
            }
            let result = await RedditAPI.shared.createMulti(named: display, owner: owner, altCredential: credential)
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
