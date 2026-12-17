import Defaults
import SwiftUI

struct Inbox: View {
  @State var router: Router
  @Environment(\.nav) private var nav
  private var folder: InboxFolder {
    nav.inboxRoute.folder
  }

  @State private var composing: ComposeSheetItem?
  @State private var refreshFeed = false
  @State private var readAll = InboxReadAll()

  @Environment(\.useTheme) private var selectedTheme

  init(router: Router) {
    self._router = .init(initialValue: router)
  }

  private func fetcher(_ routeID: UUID) -> FeedItemsManager.ItemsFetchFn {
    { after, _, _, _, context in
      guard routeID == nav.inboxRoute.id else { return nil }
      return await fetchPage(after, context: context)
    }
  }

  private func fetchPage(_ after: String?, context: FeedItemsManager.FetchContext) async -> ([RedditEntityType]?, String?)? {
    let route = nav.inboxRoute
    let folder = route.folder
    let lookingForMessage = after == nil && route.message != nil && context.credential.authorizationID == route.authorization
    let result = await RedditAPI.shared.fetchInbox(folder: folder, after: after ?? "", limit: lookingForMessage ? InboxNotifier.pageLimit : context.limit, altCredential: context.credential)
    guard !Task.isCancelled, nav.inboxRoute.id == route.id, let result, let entities = result.0 else { return nil }
    if lookingForMessage {
      nav.inboxRoute.resolveMessage(from: entities, requestID: route.id, authorization: RedditCredentialsManager.shared.selectedCredential?.authorizationID)
      presentPendingReply()
    }
    if after == nil, folder.marksRead {
      RedditCredentialsManager.profile.markInboxRead(for: context.credential.authorizationID)
    }
    let fetchedAt = Date()
    return (entities.map { data in
      var data = data
      data.helioFetchedAt = fetchedAt
      return RedditEntityType.message(Message(data: data))
    }, result.1)
  }

  private func presentPendingReply() {
    guard nav.inboxRoute.pendingReply != nil else { return }
    let account = ComposerAccount.selected
    guard let message = nav.takePendingInboxReply(for: account?.authorization, composing: composing != nil) else { return }
    composing = ComposeSheetItem(mode: .reply(Message(data: message)), account: account)
  }

  private var actions: [ScreenAction] {
    [
      .inboxFolder(folder) { nav.inboxRoute = InboxRoute(folder: $0) },
      .markAllRead { markAllRead() },
      .composeMessage { composing = ComposeSheetItem(mode: .new(recipient: ""), account: .selected) },
    ]
  }

  private func markAllRead() {
    let credential = RedditCredentialsManager.shared.selectedCredential
    let cutoff = Date().timeIntervalSince1970
    Task {
      guard await RedditAPI.shared.readAllMessages(altCredential: credential) else { return }
      RedditCredentialsManager.profile.markInboxRead(for: credential?.authorizationID)
      guard RedditCredentialsManager.shared.selectedCredential?.authorizationID == credential?.authorizationID else { return }
      readAll = InboxReadAll(generation: readAll.generation + 1, cutoff: cutoff, issuedAt: Date(), authorization: credential?.authorizationID)
    }
  }

  var body: some View {
    NavigationStack(path: $router.fullPath) {
      RedditListingFeed(feedId: "inbox-\(folder.rawValue)", title: folder == .all ? String(localized: "Inbox") : folder.title, theme: selectedTheme.lists.bg, fetch: fetcher(nav.inboxRoute.id), disableSearch: true, forceRefresh: $refreshFeed, extraActions: actions)
        .id(nav.inboxRoute.id)
        .onChange(of: InboxRefreshSignal.shared.generation) { refreshFeed = true }
        .environment(\.composeMessage) { composing = ComposeSheetItem(mode: $0, account: .selected) }
        .environment(\.inboxReadAll, readAll)
        .readableWidth()
        .injectInTabDestinations()
        .attachViewControllerToRouter(tabID: .inbox)
    }
    .onChange(of: nav.presentingSheet == nil) { _, dismissed in
      if dismissed {
        presentPendingReply()
      }
    }
    .sheet(item: $composing, onDismiss: presentPendingReply) { item in
      ComposeMessageSheet(mode: item.mode, account: item.account) {
        if folder == .sent || folder == .messages {
          refreshFeed = true
        }
      }
    }
  }
}

private struct ComposeSheetItem: Identifiable {
  let mode: ComposeMessageSheet.Mode
  let account: ComposerAccount?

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
