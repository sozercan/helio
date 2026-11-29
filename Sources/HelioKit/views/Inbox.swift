import Defaults
import SwiftUI

struct Inbox: View {
  @State var router: Router
  @State private var folder = InboxFolder.all
  @State private var composing: ComposeMessageSheet.Mode?
  @State private var refreshFeed = false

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
    return (entities.map { RedditEntityType.message(Message(data: $0)) }, result.1)
  }

  private var actions: [ScreenAction] {
    [
      .inboxFolder(folder) { folder = $0 },
      .composeMessage { composing = .new(recipient: "") },
    ]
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

extension EnvironmentValues {
  @Entry var composeMessage: ((ComposeMessageSheet.Mode) -> Void)?
}
