import Foundation

@MainActor
final class PostCommentsPrefetch {
  static let shared = PostCommentsPrefetch()

  struct Request: Hashable, Sendable {
    let account: RedditCredential.AuthorizationID?
    let postID: String
    let commentID: ThingID?
    let sort: CommentSortOption
  }

  typealias Response = Result<RedditAPI.FetchPostCommentsResponse, RequestFailure>
  typealias Fetch = @Sendable (_ subreddit: String?, _ request: Request, _ credential: RedditCredential) async -> Response

  static let lifetime: TimeInterval = 10

  private let early: EarlyRequests<Request, Response>
  private let fetch: Fetch
  private let credential: @MainActor () -> RedditCredential?

  init(
    fetch: @escaping Fetch = { subreddit, request, credential in
      await RedditAPI.shared.fetchPost(subreddit: subreddit, postID: request.postID, commentID: request.commentID, sort: request.sort, account: credential)
    },
    credential: @escaping @MainActor () -> RedditCredential? = { RedditCredentialsManager.shared.selectedCredential },
    now: @escaping () -> Date = { .now },
    sleep: @escaping @Sendable (TimeInterval) async -> Void = { try? await Task.sleep(for: .seconds($0)) },
    connectionReturns: @escaping @MainActor () -> Int = { ConnectionWatch.shared.returns },
  ) {
    self.fetch = fetch
    self.credential = credential
    early = EarlyRequests(lifetime: Self.lifetime, now: now, sleep: sleep, connectionReturns: connectionReturns)
  }

  func request(account: RedditCredential.AuthorizationID?, postID: String, commentID: ThingID?, sort: CommentSortOption) -> Request {
    Request(account: account, postID: postID, commentID: commentID, sort: sort)
  }

  func start(for dest: NavEntry) {
    guard let ref = dest.route.post else { return }
    let post = dest.post(ref)
    let subredditName = post.data?.subreddit ?? post.subreddit.feed.community?.name
    guard let credential = credential(), let authorization = credential.authorizationID else { return }
    let request = Request(account: authorization, postID: post.id, commentID: ref.comment, sort: PostView.initialSort(for: post))
    start(request, subreddit: subredditName, credential: credential)
  }

  func start(_ request: Request, subreddit: String?, credential: RedditCredential) {
    let fetch = fetch
    early.start(request) { await fetch(subreddit, request, credential) }
  }

  func take(_ request: Request, for load: CommentsLoad? = nil) -> Task<Response, Never>? {
    if let returns = early.returnsBefore(request) {
      load?.returnsBefore = returns
    }
    return early.take(request)
  }
}
