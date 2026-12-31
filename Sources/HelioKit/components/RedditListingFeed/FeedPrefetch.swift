import Defaults
import UIKit

@MainActor
final class FeedPrefetch {
  static let shared = FeedPrefetch()

  struct Request: Hashable, Sendable {
    let account: RedditCredential.AuthorizationID?
    let feed: Feed
    let sort: SubListingSortOption
    let limit: Int
    let showAll: Bool

    init(account: RedditCredential.AuthorizationID?, feed: Feed, sort: SubListingSortOption, limit: Int, showAll: Bool? = nil) {
      self.account = account
      self.feed = feed
      self.sort = sort
      self.limit = limit
      self.showAll = showAll ?? Defaults[.SubredditFeedDefSettings].showsHidden(in: feed)
    }
  }

  typealias Response = PageResult<Either<PostData, CommentData>>
  typealias Fetch = @Sendable (_ request: Request, _ credential: RedditCredential) async -> Response

  static let lifetime: TimeInterval = 10

  private let early: EarlyRequests<Request, Response>
  private let fetch: Fetch
  private let credential: @MainActor () -> RedditCredential?
  private let isUnlocked: @MainActor () -> Bool
  private let isInBackground: @MainActor () -> Bool

  init(
    fetch: @escaping Fetch = { request, credential in
      await RedditAPI.shared.fetchSubPosts(request.feed, limit: request.limit, sort: request.sort, showAll: request.showAll, account: credential)
    },
    credential: @escaping @MainActor () -> RedditCredential? = { RedditCredentialsManager.shared.selectedCredential },
    isUnlocked: @escaping @MainActor () -> Bool = { AppLock.shared.state == .unlocked },
    isInBackground: @escaping @MainActor () -> Bool = { UIApplication.shared.applicationState == .background },
    now: @escaping () -> Date = { .now },
    sleep: @escaping @Sendable (TimeInterval) async -> Void = { try? await Task.sleep(for: .seconds($0)) },
    connectionReturns: @escaping @MainActor () -> Int = { ConnectionWatch.shared.returns },
  ) {
    self.fetch = fetch
    self.credential = credential
    self.isUnlocked = isUnlocked
    self.isInBackground = isInBackground
    early = EarlyRequests(lifetime: Self.lifetime, now: now, sleep: sleep, connectionReturns: connectionReturns)
  }

  func start(for dest: NavEntry, from router: Router? = nil) {
    guard case let .feed(feed) = dest.route, !dest.hasScreenState, isUnlocked(), let credential = credential(), let authorization = credential.authorizationID, feed.path(userName: credential.userName) != nil, !isInBackground() else { return }
    let settings = Defaults[.SubredditFeedDefSettings]
    let request = Request(account: authorization, feed: feed, sort: settings.initialSort(for: feed), limit: settings.chunkLoadSize)
    let fetch = fetch
    early.start(request, from: router?.id) { await fetch(request, credential) }
  }

  func launched(into router: Router) {
    early.adopt(by: router.id)
    pathChanged(of: router)
  }

  func pathChanged(of router: Router) {
    early.cancel(openedBy: router.id) { request in
      router.fullPath.contains { $0.route == .feed(request.feed) }
    }
  }

  func returnsBefore(_ request: Request) -> Int? {
    early.returnsBefore(request)
  }

  func take(_ request: Request) -> Task<Response, Never>? {
    early.take(request)
  }
}
