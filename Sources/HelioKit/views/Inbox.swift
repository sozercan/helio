import Defaults
import SwiftUI

struct Inbox: View {
  let window: WindowState

  private var nav: Nav {
    window.nav
  }

  private var folder: InboxFolder {
    nav.inboxRoute.folder
  }

  @State private var composing: ComposeSheetItem?
  @State private var refresher = FeedRefresher()
  @State private var readAll = InboxReadAll()

  @Environment(\.useTheme) private var selectedTheme
  @Environment(\.screenAccount) private var account

  private func fetcher(_ routeID: UUID) -> FeedItemsManager.ItemsFetchFn {
    { after, _, _, _, context in
      guard routeID == nav.inboxRoute.id else { return .failure(.cancelled) }
      return await fetchPage(after, context: context)
    }
  }

  private func fetchPage(_ after: String?, context: FeedItemsManager.FetchContext) async -> PageResult<RedditEntityType> {
    let route = nav.inboxRoute
    let folder = route.folder
    let lookingForMessage = after == nil && route.message != nil && context.credential.authorizationID == route.authorization
    let result = await RedditAPI.shared.fetchInbox(folder: folder, after: after ?? "", limit: lookingForMessage ? InboxNotifier.pageLimit : context.limit, account: context.credential)
    guard !Task.isCancelled, nav.inboxRoute.id == route.id else { return .failure(.cancelled) }
    guard case let .success(page) = result else { return result.map { $0.compactMap { _ in nil } } }
    if lookingForMessage {
      nav.inboxRoute.resolveMessage(from: page.items, requestID: route.id, authorization: context.credential.authorizationID)
      presentPendingReply()
    }
    if after == nil, folder.marksRead {
      RedditCredentialsManager.profile.markInboxRead(for: context.credential.authorizationID)
    }
    let fetchedAt = Date()
    return .success(page.compactMap { data in
      var data = data
      data.helioFetchedAt = fetchedAt
      return .message(Message(data: data))
    })
  }

  private func presentPendingReply() {
    guard nav.inboxRoute.pendingReply != nil else { return }
    let account = ScreenAccount.selected
    guard let message = window.takePendingInboxReply(for: account?.authorization, composing: composing != nil) else { return }
    composing = ComposeSheetItem(mode: .reply(Message(data: message)), account: account)
  }

  private var actions: [ScreenAction] {
    [
      .inboxFolder(folder) { nav.inboxRoute = InboxRoute(folder: $0) },
      .markAllRead { markAllRead() },
      .composeMessage { composing = ComposeSheetItem(mode: .new(recipient: ""), account: account) },
    ]
  }

  private func markAllRead() {
    guard let credential = account?.credential else { return }
    let cutoff = Date().timeIntervalSince1970
    Task {
      guard await RedditAPI.shared.readAllMessages(account: credential) else { return }
      RedditCredentialsManager.profile.markInboxRead(for: credential.authorizationID)
      readAll = InboxReadAll(generation: readAll.generation + 1, cutoff: cutoff, issuedAt: Date(), authorization: credential.authorizationID)
    }
  }

  var body: some View {
    @Bindable var router = nav[.inbox]
    NavigationStack(path: $router.fullPath) {
      RedditListingFeed(feedId: "inbox-\(folder.rawValue)", title: folder == .all ? String(localized: "Inbox") : folder.title, theme: selectedTheme.lists.bg, fetch: fetcher(nav.inboxRoute.id), disableSearch: true, refresher: refresher, extraActions: actions)
        .id(nav.inboxRoute.id)
        .onChange(of: InboxRefreshSignal.shared.generation) { refresher.refresh() }
        .environment(\.composeMessage) { composing = ComposeSheetItem(mode: $0, account: account) }
        .environment(\.inboxReadAll, readAll)
        .readableWidth()
        .injectInTabDestinations(.tab(.inbox))
        .attachViewControllerToRouter(tabID: .inbox)
    }
    .onChange(of: window.isInboxReplyBlocked, initial: true) { _, blocked in
      if !blocked {
        presentPendingReply()
      }
    }
    .sheet(item: $composing, onDismiss: presentPendingReply) { item in
      ComposeMessageSheet(mode: item.mode, account: item.account) {
        if folder == .sent || folder == .messages {
          refresher.refresh()
        }
      }
    }
  }
}

private struct ComposeSheetItem: Identifiable {
  let mode: ComposeMessageSheet.Mode
  let account: ScreenAccount?

  var id: String {
    switch mode {
    case let .new(recipient): "new-\(recipient)"
    case let .reply(message): "reply-\(message.id)"
    }
  }
}

struct InboxReadAll: Equatable {
  var generation = 0
  var cutoff: TimeInterval = 0
  var issuedAt = Date.distantPast
  var authorization: RedditCredential.AuthorizationID?

  func applies(to data: MessageData, currentAuthorization: RedditCredential.AuthorizationID?) -> Bool {
    guard generation > 0, authorization != nil, authorization == currentAuthorization,
          data.helioReadAllGeneration != generation,
          let fetchedAt = data.helioFetchedAt, fetchedAt <= issuedAt
    else { return false }
    return true
  }
}

extension EnvironmentValues {
  @Entry var inboxReadAll = InboxReadAll()
  @Entry var composeMessage: ((ComposeMessageSheet.Mode) -> Void)?
}
