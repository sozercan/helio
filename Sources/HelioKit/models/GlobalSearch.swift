import Defaults
import Foundation

enum SearchType: String, Codable, CaseIterable {
  case subreddit = "Subreddit"
  case user = "User"
  case post = "Post"

  var title: String {
    switch self {
    case .subreddit: String(localized: "Subreddits")
    case .user: String(localized: "Users")
    case .post: String(localized: "Posts")
    }
  }
}

@MainActor
final class GlobalSearch {
  struct Query: Equatable {
    var text = ""
    var type: SearchType = .subreddit
    var sorting: SearchSort = .relevance(.all)

    var trimmed: String {
      text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
  }

  enum Trigger { case edit, submit, refresh }

  typealias Page = (entities: [RedditEntityType], after: String?)
  typealias Fetch = @MainActor (Query, String?, FeedItemsManager.FetchContext) async -> Page?

  private(set) lazy var manager = FeedItemsManager(
    sorting: nil,
    hideFilteredSubreddits: true,
    hideFilteredContent: true,
    contentFilter: contentFilter,
    currentCredential: currentCredential,
    fetchFn: { [weak self] after, _, _, _, context in
      guard let self, let page = await self.fetch(self.active, after, context) else { return nil }
      return (page.entities, page.after == after ? nil : page.after)
    },
  )
  let subreddit = Subreddit(.all)
  private var active = Query()
  private var task: Task<Void, Never>?
  private let fetch: Fetch
  private let currentCredential: @MainActor () -> RedditCredential?
  private let contentFilter: @MainActor () -> ContentFilter

  init(
    currentCredential: @escaping @MainActor () -> RedditCredential? = { RedditCredentialsManager.shared.selectedCredential },
    contentFilter: @escaping @MainActor () -> ContentFilter = { ContentFilter(CachedDefaults[.ContentFilterDefSettings]) },
    directoryAPI: RedditAPI = .shared,
    fetch: Fetch? = nil,
  ) {
    let authorization = currentCredential()?.authorizationID
    self.currentCredential = {
      guard let credential = currentCredential(), credential.authorizationID == authorization else { return nil }
      return credential
    }
    self.contentFilter = contentFilter
    self.fetch = fetch ?? { [subreddit] query, after, context in
      switch query.type {
      case .subreddit:
        guard let page = await directoryAPI.searchSubreddits(query.text, after: after, limit: context.limit, altCredential: context.credential) else { return nil }
        return (page.communities.map { .subreddit(Subreddit(data: $0)) }, page.after)
      case .user:
        guard let page = await directoryAPI.searchUsers(query.text, after: after, limit: context.limit, altCredential: context.credential) else { return nil }
        context.visibility.tally.add(page.unavailable)
        return (page.users.map { .user(User(data: $0)) }, page.after)
      case .post:
        guard let (entities, next) = await subreddit.fetchPosts(after: after, search: FeedQuery(text: query.text), searchSort: query.sorting, contentWidth: context.contentWidth, limit: context.limit, altCredential: context.credential, visibility: context.visibility, layoutScope: .standard), let entities else { return nil }
        let posts = entities.filter { entity in
          if case .post = entity {
            return true
          }
          return false
        }
        context.visibility.tally.add(entities.count - posts.count)
        return (posts, next)
      }
    }
  }

  var posts: [Post] {
    manager.entities.compactMap { entity in
      guard case let .post(post) = entity else { return nil }
      return post
    }
  }

  deinit {
    task?.cancel()
  }

  @discardableResult
  func run(_ input: Query, trigger: Trigger = .edit) -> Task<Void, Never>? {
    let query = Query(text: input.trimmed, type: input.type, sorting: input.type == .post ? input.sorting : .relevance(.all))
    if query != active {
      active = query
      manager.discardResults()
    } else if trigger == .edit || (trigger == .submit && manager.initialLoadStarted && !manager.displayMode.isError) {
      return task
    }
    task?.cancel()
    guard !query.text.isEmpty else {
      task = nil
      return nil
    }
    let request = Task { [weak manager] in
      if trigger == .edit {
        try? await Task.sleep(for: .milliseconds(250))
      }
      guard let manager, !Task.isCancelled else { return }
      await manager.reload()
    }
    task = request
    return request
  }
}
