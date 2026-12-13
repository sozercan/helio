import Defaults
import SwiftUI

struct Inbox: View {
  @State var router: Router
  @State private var folder = InboxFolder.all
  @State private var composing: ComposeMessageSheet.Mode?
  @State private var refreshFeed = false
  @State private var readAll = InboxReadAll()

  @Environment(\.useTheme) private var selectedTheme

  init(router: Router) {
    self._router = .init(initialValue: router)
  }

  func fetcher(_ after: String?, _ sorting: SubListingSortOption?, _ searchQuery: String?, _ flair: String?, _ context: FeedItemsManager<SubListingSortOption>.FetchContext) async -> ([RedditEntityType]?, String?)? {
    let folder = folder
    guard let result = await RedditAPI.shared.fetchInbox(folder: folder, after: after ?? "", limit: context.limit, altCredential: context.credential), let entities = result.0 else {
      return nil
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

  private var actions: [ScreenAction] {
    [
      .inboxFolder(folder) { folder = $0 },
      .markAllRead { markAllRead() },
      .composeMessage { composing = .new(recipient: "") },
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
      RedditListingFeed(feedId: "inbox-\(folder.rawValue)", title: folder == .all ? String(localized: "Inbox") : folder.title, theme: selectedTheme.lists.bg, fetch: fetcher, disableSearch: true, forceRefresh: $refreshFeed, extraActions: actions)
        .id(folder)
        .onChange(of: InboxRefreshSignal.shared.generation) {
          if let requested = InboxRefreshSignal.shared.folder, requested != folder {
            folder = requested
          } else {
            refreshFeed = true
          }
        }
        .environment(\.composeMessage) { composing = $0 }
        .environment(\.inboxReadAll, readAll)
        .readableWidth()
        .injectInTabDestinations()
        .attachViewControllerToRouter(tabID: .inbox)
    }
    .sheet(item: Binding(get: { composing.map(ComposeSheetItem.init) }, set: { composing = $0?.mode })) { item in
      ComposeMessageSheet(mode: item.mode) {
        if folder == .sent || folder == .messages {
          refreshFeed = true
        }
      }
    }
  }
}

private struct ComposeSheetItem: Identifiable {
  let mode: ComposeMessageSheet.Mode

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
