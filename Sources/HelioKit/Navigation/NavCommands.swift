import Defaults
import SwiftUI

struct NavCommands: Commands {
  @FocusedValue(\.windowState) private var focusedWindow
  @Default(.GeneralDefSettings) private var generalDefSettings

  private var window: WindowState? {
    AppLock.shared.state == .unlocked ? focusedWindow : nil
  }

  private func screenAction(_ id: ScreenAction.ID) -> ScreenAction? {
    guard let window, !covered, let action = window.commandTargets.action(id) else { return nil }
    return action.guarded { !window.commandTargets.isCovered(nav: window.nav) }
  }

  private var covered: Bool {
    guard let window else { return true }
    return window.commandTargets.isCoveredObservably(nav: window.nav)
  }

  private func isCovered() -> Bool {
    guard let window else { return true }
    return window.commandTargets.isCovered(nav: window.nav)
  }

  private func accountsAction() -> ScreenAction? {
    guard let window, !covered else { return nil }
    let action = ScreenAction.switchAccount(
      selectedID: generalDefSettings.redditCredentialSelectedID,
      addAccount: { [weak nav = window.nav] in nav?.present(.editingCredential(.init())) },
      logOut: { [weak logOut = window.logOut] in logOut?.ask($0) },
    )
    return action?.guarded { !isCovered() }
  }

  private func actionMenu(_ action: ScreenAction?, title: String, placeholder: ScreenAction? = nil) -> some View {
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
      Button("Settings…", systemImage: "gearshape") { window?.nav.activeTab = .settings }
        .keyboardShortcut(",")
        .disabled(window == nil)
      actionMenu(accountsAction(), title: "Accounts")
    }

    CommandGroup(after: .pasteboard) {
      Divider()
      Button("Find…", systemImage: "magnifyingglass") {
        if let window {
          window.commandTargets.find(nav: window.nav)
        }
      }
      .keyboardShortcut("f")
      .disabled(covered || window?.commandTargets.canFind() != true)
    }

    CommandGroup(before: .toolbar) {
      Button("Refresh", systemImage: "arrow.clockwise") {
        if let window {
          window.commandTargets.refresh(nav: window.nav)
        }
      }
      .keyboardShortcut("r")
      .disabled(window.map { !$0.commandTargets.canRefresh(nav: $0.nav) } ?? true)

      Divider()
      actionMenu(screenAction(.sortPosts), title: "Sort Posts", placeholder: .sortPosts(SubListingSortOption?.none) { _ in })
      actionMenu(screenAction(.feedOptions), title: "Feed Options", placeholder: .feedOptions(layout: .large, setLayout: { _ in }, filters: [], selected: nil, select: { _ in }))
      actionMenu(screenAction(.sortComments), title: "Sort Comments", placeholder: .sortComments(nil) { _ in })
    }

    CommandMenu("Go") {
      Button("Posts", systemImage: "doc.text.image") { window?.nav.activeTab = .posts }
        .keyboardShortcut("1")
      Button("Inbox", systemImage: "bell") { window?.nav.activeTab = .inbox }
        .keyboardShortcut("2")
      Button("Me", systemImage: "person") { window?.nav.activeTab = .me }
        .keyboardShortcut("3")
      Button("Search", systemImage: "magnifyingglass") { window?.nav.activeTab = .search }
        .keyboardShortcut("4")

      Divider()

      Button("Back", systemImage: "chevron.backward") { window?.nav.back() }
        .keyboardShortcut("[")
        .disabled(window?.nav.activeRouter.canGoBack != true)

      let info = screenAction(.subredditInfo)
      Button(info?.title ?? "About Subreddit", systemImage: "info.circle") { info?.perform() }
        .disabled(info == nil)
    }

    CommandMenu("Post") {
      Button("Previous Post", systemImage: "chevron.up") { openAdjacentPost(-1) }
        .keyboardShortcut(.upArrow, modifiers: [.command, .option])
        .disabled(!canOpenAdjacentPost(-1))
      Button("Next Post", systemImage: "chevron.down") { openAdjacentPost(1) }
        .keyboardShortcut(.downArrow, modifiers: [.command, .option])
        .disabled(!canOpenAdjacentPost(1))

      Divider()

      let post = covered ? nil : window?.commandTargets.openPost
      Button(post?.post?.data?.likes == true ? "Remove Upvote" : "Upvote", systemImage: "arrow.up") {
        if let post = post?.post, !isCovered() {
          Task { _ = await post.vote(.up) }
        }
      }
      .keyboardShortcut("u", modifiers: [.command, .shift])
      .disabled(post?.post?.data == nil || post?.post?.data?.archived == true)
      Button(post?.post?.data?.likes == false ? "Remove Downvote" : "Downvote", systemImage: "arrow.down") {
        if let post = post?.post, !isCovered() {
          Task { _ = await post.vote(.down) }
        }
      }
      .keyboardShortcut("d", modifiers: [.command, .shift])
      .disabled(post?.post?.data == nil || post?.post?.data?.archived == true)
      Button("Reply", systemImage: "arrowshape.turn.up.left") {
        if !isCovered() {
          post?.reply?()
        }
      }
      .keyboardShortcut("r", modifiers: [.command, .shift])
      .disabled(post?.reply == nil || post?.post?.data?.acceptsReplies != true)
    }
  }

  private func canOpenAdjacentPost(_ offset: Int) -> Bool {
    guard let window else { return false }
    return window.commandTargets.canOpenAdjacentPost(offset, nav: window.nav)
  }

  private func openAdjacentPost(_ offset: Int) {
    if let window {
      window.commandTargets.openAdjacentPost(offset, nav: window.nav)
    }
  }
}
