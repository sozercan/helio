import Foundation

@MainActor
final class PostCommentsPrefetch {
  static let shared = PostCommentsPrefetch()

  struct Request: Hashable, Sendable {
    let account: RedditCredential.AuthorizationID?
    let postID: String
    let commentID: String?
    let sort: CommentSortOption
  }

  typealias Response = Result<RedditAPI.FetchPostCommentsResponse, RequestFailure>
  typealias Fetch = @Sendable (_ subreddit: String, _ request: Request, _ credential: RedditCredential) async -> Response

  static let lifetime: TimeInterval = 10

  private struct Pending {
    let task: Task<Response, Never>
    let started: Date
  }

  private var pending: [Request: Pending] = [:]
  private let fetch: Fetch
  private let now: () -> Date
  private let credential: @MainActor () -> RedditCredential?
  private let sleep: @Sendable (TimeInterval) async -> Void

  init(
    fetch: @escaping Fetch = { subreddit, request, credential in
      await RedditAPI.shared.fetchPost(subreddit: subreddit, postID: request.postID, commentID: request.commentID, sort: request.sort, account: credential)
    },
    credential: @escaping @MainActor () -> RedditCredential? = { RedditCredentialsManager.shared.selectedCredential },
    now: @escaping () -> Date = { .now },
    sleep: @escaping @Sendable (TimeInterval) async -> Void = { try? await Task.sleep(for: .seconds($0)) },
  ) {
    self.fetch = fetch
    self.credential = credential
    self.now = now
    self.sleep = sleep
  }

  func request(account: RedditCredential.AuthorizationID?, postID: String, commentID: String?, sort: CommentSortOption) -> Request {
    Request(account: account, postID: postID, commentID: commentID, sort: sort)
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
    guard let credential = credential(), let authorization = credential.authorizationID else { return }
    let request = Request(account: authorization, postID: post.id, commentID: commentID, sort: PostView.initialSort(for: post))
    start(request, subreddit: subredditName, credential: credential)
  }

  func start(_ request: Request, subreddit: String, credential: RedditCredential) {
    let time = now()
    for (key, entry) in pending where time.timeIntervalSince(entry.started) >= Self.lifetime {
      entry.task.cancel()
      pending[key] = nil
    }
    guard pending[request] == nil else { return }
    let fetch = fetch, sleep = sleep
    pending[request] = Pending(task: Task.detached(priority: .userInitiated) { await fetch(subreddit, request, credential) }, started: time)
    Task { [weak self] in
      await sleep(Self.lifetime)
      self?.expire(request, startedAt: time)
    }
  }

  private func expire(_ request: Request, startedAt time: Date) {
    guard let entry = pending[request], entry.started == time else { return }
    entry.task.cancel()
    pending[request] = nil
  }

  func take(_ request: Request) -> Task<Response, Never>? {
    guard let entry = pending.removeValue(forKey: request) else { return nil }
    guard now().timeIntervalSince(entry.started) < Self.lifetime else {
      entry.task.cancel()
      return nil
    }
    return entry.task
  }
}
