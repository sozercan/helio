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

    var trimmed: String {
      text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
  }

  enum Trigger { case edit, submit, refresh }

  typealias Fetch = @MainActor (Query, FeedItemsManager.FetchContext) async -> [RedditEntityType]?

  private(set) lazy var manager = FeedItemsManager(
    sorting: nil,
    hideFilteredSubreddits: true,
    hideFilteredContent: true,
    contentFilter: contentFilter,
    currentCredential: currentCredential,
    fetchFn: { [weak self] _, _, _, _, context in
      guard let self, let rows = await self.fetch(self.active, context) else { return nil }
      return (rows, nil)
    },
  )
  let subreddit = Subreddit(id: "all")
  private var active = Query()
  private var task: Task<Void, Never>?
  private let fetch: Fetch
  private let currentCredential: @MainActor () -> RedditCredential?
  private let contentFilter: @MainActor () -> ContentFilter

  init(
    currentCredential: @escaping @MainActor () -> RedditCredential? = { RedditCredentialsManager.shared.selectedCredential },
    contentFilter: @escaping @MainActor () -> ContentFilter = { ContentFilter(CachedDefaults[.ContentFilterDefSettings]) },
    fetch: Fetch? = nil,
  ) {
    let authorization = currentCredential()?.authorizationID
    self.currentCredential = {
      guard let credential = currentCredential(), credential.authorizationID == authorization else { return nil }
      return credential
    }
    self.contentFilter = contentFilter
    self.fetch = fetch ?? { [subreddit] query, context in
      switch query.type {
      case .subreddit:
        return await RedditAPI.shared.searchSubreddits(query.text, altCredential: context.credential)?.map { .subreddit(Subreddit(data: $0)) }
      case .user:
        return await RedditAPI.shared.searchUsers(query.text, altCredential: context.credential)?.map { .user(User(data: $0)) }
      case .post:
        let result = await subreddit.fetchPosts(searchText: query.text, contentWidth: context.contentWidth, limit: context.limit, altCredential: context.credential, visibility: context.visibility)
        return result?.0?.filter { entity in
          if case .post = entity {
            return true
          }
          return false
        }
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
    let query = Query(text: input.trimmed, type: input.type)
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
