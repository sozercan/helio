import Foundation

@MainActor
final class PostCommentsPrefetch {
  static let shared = PostCommentsPrefetch()

  struct Request: Hashable, Sendable {
    let account: UUID?
    let postID: String
    let commentID: String?
    let sort: CommentSortOption
  }

  typealias Response = RedditAPI.FetchPostCommentsResponse
  typealias Fetch = @Sendable (_ subreddit: String, _ request: Request) async -> Response?

  static let lifetime: TimeInterval = 10

  private struct Pending {
    let task: Task<Response?, Never>
    let started: Date
  }

  private var pending: [Request: Pending] = [:]
  private let fetch: Fetch
  private let now: () -> Date
  private let account: @MainActor () -> UUID?

  init(
    fetch: @escaping Fetch = { subreddit, request in
      await RedditAPI.shared.fetchPost(subreddit: subreddit, postID: request.postID, commentID: request.commentID, sort: request.sort)
    },
    account: @escaping @MainActor () -> UUID? = { RedditCredentialsManager.shared.selectedCredential?.id },
    now: @escaping () -> Date = { .now },
  ) {
    self.fetch = fetch
    self.account = account
    self.now = now
  }

  func request(postID: String, commentID: String?, sort: CommentSortOption) -> Request {
    Request(account: account(), postID: postID, commentID: commentID, sort: sort)
  }

  func start(for dest: Router.NavDest) {
    let post: Post, commentID: String?
    switch dest {
    case let .reddit(.post(opened)):
      (post, commentID) = (opened, nil)
    case let .reddit(.postHighlighted(opened, highlightID)):
      (post, commentID) = (opened, highlightID)
    default:
      return
    }
    guard let subreddit = post.helioData?.subreddit else { return }
    let subredditName = post.data?.subreddit ?? subreddit.data?.display_name ?? subreddit.id
    start(request(postID: post.id, commentID: commentID, sort: PostView.initialSort(for: post)), subreddit: subredditName)
  }

  func start(_ request: Request, subreddit: String) {
    let time = now()
    pending = pending.filter { time.timeIntervalSince($0.value.started) < Self.lifetime }
    guard pending[request] == nil else { return }
    let fetch = fetch
    pending[request] = Pending(task: Task.detached(priority: .userInitiated) { await fetch(subreddit, request) }, started: time)
  }

  func take(_ request: Request) -> Task<Response?, Never>? {
    guard let entry = pending.removeValue(forKey: request), now().timeIntervalSince(entry.started) < Self.lifetime else { return nil }
    return entry.task
  }
}
