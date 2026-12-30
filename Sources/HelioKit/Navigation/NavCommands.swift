import Defaults
import SwiftUI

struct NavCommands: Commands {
  @FocusedValue(\.commandWindow) private var focusedWindow
  @Default(.GeneralDefSettings) private var generalDefSettings

  private var window: CommandWindow? {
    AppLock.shared.state == .unlocked ? focusedWindow : nil
  }

  private func screenAction(_ id: ScreenAction.ID) -> ScreenAction? {
    window?.action { $0.commandTargets.action(id) }
  }

  private func accountsAction() -> ScreenAction? {
    window?.action { window in
      ScreenAction.switchAccount(
        selectedID: generalDefSettings.redditCredentialSelectedID,
        addAccount: { [weak nav = window.nav] in nav?.present(.editingCredential(.init())) },
        logOut: { [weak logOut = window.logOut] in logOut?.ask($0) },
      )
    }
  }

  private func command(_ title: LocalizedStringKey, systemImage: String, when available: (WindowState) -> Bool = { _ in true }, perform: @escaping (WindowState) -> Void) -> some View {
    Button(title, systemImage: systemImage) { window?.perform(perform) }
      .disabled(window?.read(available) != true)
  }

  private func actionMenu(_ action: ScreenAction?, title: LocalizedStringKey, placeholder: ScreenAction? = nil) -> some View {
    Menu(title) {
      if case let .menu(entries) = (action ?? placeholder)?.content {
        ScreenActionMenuItems(entries: entries)
          .disabled(action == nil)
      }
    }
    .disabled(action == nil)
  }

  var body: some Commands {
    #if targetEnvironment(macCatalyst)
      CommandGroup(after: .appInfo) {
        if MacUpdater.shared.isAvailable {
          Button("Check for Updates…") { MacUpdater.shared.checkForUpdates() }
            .disabled(!MacUpdater.shared.canCheckForUpdates)
        }
      }
    #endif

    CommandGroup(replacing: .appSettings) {
      command("Settings…", systemImage: "gearshape") { $0.nav.activeTab = .settings }
        .keyboardShortcut(",")
      actionMenu(accountsAction(), title: "Accounts")
    }

    CommandGroup(after: .pasteboard) {
      Divider()
      command("Find…", systemImage: "magnifyingglass", when: { $0.commandTargets.canFind() }, perform: { $0.commandTargets.find(nav: $0.nav) })
        .keyboardShortcut("f")
    }

    CommandGroup(before: .toolbar) {
      command("Refresh", systemImage: "arrow.clockwise", when: { $0.commandTargets.canRefresh }, perform: { $0.commandTargets.refresh() })
        .keyboardShortcut("r")

      Divider()
      actionMenu(screenAction(.sortPosts), title: "Sort Posts", placeholder: .sortPosts(SubListingSortOption?.none) { _ in })
      actionMenu(screenAction(.feedOptions), title: "Feed Options", placeholder: .feedOptions(layout: .large, setLayout: { _ in }, filters: [], selected: nil, select: { _ in }))
      actionMenu(screenAction(.sortComments), title: "Sort Comments", placeholder: .sortComments(nil) { _ in })
    }

    CommandMenu("Go") {
      command("Posts", systemImage: "doc.text.image") { $0.nav.activeTab = .posts }
        .keyboardShortcut("1")
      command("Inbox", systemImage: "bell") { $0.nav.activeTab = .inbox }
        .keyboardShortcut("2")
      command("Me", systemImage: "person") { $0.nav.activeTab = .me }
        .keyboardShortcut("3")
      command("Search", systemImage: "magnifyingglass") { $0.nav.activeTab = .search }
        .keyboardShortcut("4")

      Divider()

      command("Back", systemImage: "chevron.backward", when: { $0.nav.activeRouter.canGoBack }, perform: { $0.nav.back() })
        .keyboardShortcut("[")

      let info = screenAction(.subredditInfo)
      Button(info?.title ?? String(localized: "About Subreddit"), systemImage: "info.circle") { info?.perform() }
        .disabled(info == nil)
    }

    CommandMenu("Post") {
      command("Previous Post", systemImage: "chevron.up", when: { $0.commandTargets.canOpenAdjacentPost(-1, nav: $0.nav) }, perform: { $0.commandTargets.openAdjacentPost(-1, nav: $0.nav) })
        .keyboardShortcut(.upArrow, modifiers: [.command, .option])
      command("Next Post", systemImage: "chevron.down", when: { $0.commandTargets.canOpenAdjacentPost(1, nav: $0.nav) }, perform: { $0.commandTargets.openAdjacentPost(1, nav: $0.nav) })
        .keyboardShortcut(.downArrow, modifiers: [.command, .option])

      Divider()

      let post = window?.read(\.commandTargets.openPost)
      let data = post?.post?.data
      command(data?.likes == true ? "Remove Upvote" : "Upvote", systemImage: "arrow.up", when: { _ in data != nil && data?.archived != true }, perform: { _ in vote(.up, on: post) })
        .keyboardShortcut("u", modifiers: [.command, .shift])
      command(data?.likes == false ? "Remove Downvote" : "Downvote", systemImage: "arrow.down", when: { _ in data != nil && data?.archived != true }, perform: { _ in vote(.down, on: post) })
        .keyboardShortcut("d", modifiers: [.command, .shift])
      command("Reply", systemImage: "arrowshape.turn.up.left", when: { _ in post?.reply != nil && data?.acceptsReplies == true }, perform: { _ in post?.reply?() })
        .keyboardShortcut("r", modifiers: [.command, .shift])
    }
  }

  private func vote(_ action: RedditAPI.VoteAction, on post: CommandTargets.Target?) {
    if let vote = post?.vote {
      Task { _ = await vote(action) }
    }
  }
}
