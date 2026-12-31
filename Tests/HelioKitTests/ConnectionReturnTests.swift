import Defaults
import SwiftUI
import Synchronization
import Testing
@testable import HelioKit

@MainActor
struct ConnectionReturnTests {
  @MainActor
  private final class Settling {
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private(set) var started = 0

    func wait() async {
      await withCheckedContinuation {
        waiting.append($0)
        started += 1
      }
    }

    func finish() {
      waiting.forEach { $0.resume() }
      waiting = []
    }
  }

  private func waitUntil(_ condition: () -> Bool) async {
    for _ in 0 ..< 10000 where !condition() {
      try? await Task.sleep(for: .milliseconds(1))
    }
  }

  private static func credential(lastRefresh: Date = Date()) -> RedditCredential {
    RedditCredential(apiAppID: "placeholder-client-id", accessToken: "placeholder-token", refreshToken: "placeholder-grant", lastRefresh: lastRefresh)
  }

  private static let expired = Date(timeIntervalSinceNow: -7200)

  private func post(_ id: String) -> RedditEntityType {
    .post(Post(data: PostData.fixture(id: id), fetchAvatar: false))
  }

  @Test func onlyAReturnThatHasSettledCounts() async {
    let settling = Settling()
    let watch = ConnectionWatch { _ in await settling.wait() }
    watch.pathChanged(isSatisfied: true)
    watch.pathChanged(isSatisfied: false)
    watch.pathChanged(isSatisfied: true)
    await waitUntil { settling.started == 1 }
    #expect(watch.returns == 0)
    #expect(watch.isOffline)
    settling.finish()
    await waitUntil { watch.returns > 0 }
    #expect(watch.returns == 1)
    #expect(!watch.isOffline)
    #expect(settling.started == 1)
    watch.pathChanged(isSatisfied: false)
    #expect(watch.isOffline)
  }

  @Test func aSwitchBetweenNetworksIsNotASecondReturn() async {
    let settling = Settling()
    let watch = ConnectionWatch { _ in await settling.wait() }
    for count in 1 ... 2 {
      watch.pathChanged(isSatisfied: false)
      watch.pathChanged(isSatisfied: true)
      watch.pathChanged(isSatisfied: true)
      await waitUntil { settling.started == count }
      settling.finish()
      await waitUntil { watch.returns == count }
      watch.pathChanged(isSatisfied: true)
      #expect(watch.returns == count)
      #expect(settling.started == count)
    }
  }

  @Test func aConnectionThatKeepsDroppingCountsOnlyWhenItStays() async {
    let settling = Settling()
    let watch = ConnectionWatch { _ in await settling.wait() }
    for drop in 1 ... 10 {
      watch.pathChanged(isSatisfied: false)
      watch.pathChanged(isSatisfied: true)
      await waitUntil { settling.started == drop }
    }
    #expect(watch.returns == 0)
    watch.pathChanged(isSatisfied: false)
    settling.finish()
    watch.pathChanged(isSatisfied: true)
    await waitUntil { settling.started == 11 }
    #expect(watch.returns == 0)
    settling.finish()
    await waitUntil { watch.returns > 0 }
    #expect(watch.returns == 1)
  }

  @Test func aFeedThatLostItsConnectionRetriesOncePerReturn() async {
    var returns = 0
    var requests = 0
    let credential = Self.credential()
    let manager = FeedItemsManager(sorting: nil, currentCredential: { credential }, rateLimitedUntil: { _, _ in nil }, connectionReturns: { returns }, fetchFn: { _, _, _, _, _ in
      requests += 1
      return .failure(.network(.notConnectedToInternet))
    })
    await manager.reload()
    #expect(!manager.canRetryByItself)
    for expected in 2 ... 4 {
      returns += 1
      #expect(manager.canRetryByItself)
      await manager.retryByItself()
      #expect(requests == expected)
      #expect(!manager.canRetryByItself)
    }
    #expect(manager.displayMode == .error(.reload, .network(.notConnectedToInternet)))
  }

  @Test func aReturnDuringALoadStillCountsWhenThatLoadFails() async {
    var returns = 0
    let credential = Self.credential()
    let manager = FeedItemsManager(sorting: nil, currentCredential: { credential }, rateLimitedUntil: { _, _ in nil }, connectionReturns: { returns }, fetchFn: { _, _, _, _, _ in
      returns = 1
      return .failure(.network(.networkConnectionLost))
    })
    await manager.reload()
    #expect(manager.canRetryByItself)
  }

  @Test(arguments: [RequestFailure.notSignedIn, .cancelled, .rateLimited(until: nil), .refused, .status(403), .status(404), .status(503), .unreadable, .network(nil), .network(.cancelled), .network(.userAuthenticationRequired), .network(.cannotDecodeContentData)])
  func otherFailuresWaitForATap(failure: RequestFailure) async {
    var returns = 0
    let credential = Self.credential()
    let manager = FeedItemsManager(sorting: nil, currentCredential: { credential }, rateLimitedUntil: { _, _ in nil }, connectionReturns: { returns }, fetchFn: { _, _, _, _, _ in .failure(failure) })
    await manager.reload()
    returns = 1
    #expect(!manager.canRetryByItself)

    let session = PostSession(account: nil, sort: .confidence)
    _ = session.commentsLoad.begin(connectionReturns: 0)
    session.finishLoading(failure, showsAtOnce: true)
    #expect(!session.canRetryByItself(as: credential, connectionReturns: 1))
  }

  @Test func aFailedNextPageLoadsWithoutReplacingTheFeed() async {
    var returns = 0
    var online = true
    var requested: [String?] = []
    let credential = Self.credential()
    let manager = FeedItemsManager(sorting: nil, currentCredential: { credential }, rateLimitedUntil: { _, _ in nil }, connectionReturns: { returns }, fetchFn: { after, _, _, _, _ in
      requested.append(after)
      guard online else { return .failure(.network(.notConnectedToInternet)) }
      return after == nil ? .page([self.post("a")], "p2") : .page([self.post("b")], nil)
    })
    await manager.reload()
    online = false
    await manager.loadMore()
    #expect(manager.displayMode == .error(.page, .network(.notConnectedToInternet)))
    online = true
    returns = 1
    #expect(manager.canRetryByItself)
    await manager.retryByItself()
    #expect(requested == [nil, "p2", "p2"])
    #expect(manager.entities.map(\.id) == ["a", "b"])
  }

  @Test func aFailedRefreshLeavesTheFeedBeingReadAlone() async {
    var returns = 0
    var online = true
    let credential = Self.credential()
    let manager = FeedItemsManager(sorting: nil, currentCredential: { credential }, rateLimitedUntil: { _, _ in nil }, connectionReturns: { returns }, fetchFn: { _, _, _, _, _ in
      online ? .page([self.post("a")], "p2") : .failure(.network(.notConnectedToInternet))
    })
    await manager.reload()
    online = false
    await manager.reload()
    returns = 1
    #expect(manager.displayMode == .error(.reload, .network(.notConnectedToInternet)))
    #expect(!manager.canRetryByItself)
  }

  @Test(arguments: [false, true]) func aRateLimitEndsTheRetryAndSchedulesNothing(answeredByReddit: Bool) async {
    var returns = 0
    var requests = 0
    let sleeps = Mutex(0)
    var limitedUntil: Date?
    let resetAt = Date(timeIntervalSinceNow: 60)
    let credential = Self.credential()
    let manager = FeedItemsManager(sorting: nil, currentCredential: { credential }, rateLimitedUntil: { _, _ in limitedUntil }, sleepUntil: { _ in sleeps.withLock { $0 += 1 } }, connectionReturns: { returns }, fetchFn: { _, _, _, _, _ in
      requests += 1
      return .failure(requests == 1 ? .network(.notConnectedToInternet) : .rateLimited(until: resetAt))
    })
    await manager.reload()
    limitedUntil = answeredByReddit ? nil : resetAt
    returns = 1
    await manager.retryByItself()
    #expect(requests == (answeredByReddit ? 2 : 1))
    #expect(manager.displayMode == .error(.reload, .rateLimited(until: resetAt)))
    #expect(!manager.canRetryByItself)
    try? await Task.sleep(for: .milliseconds(100))
    #expect(sleeps.withLock { $0 } == 0)
    manager.discardResults()
  }

  @Test func aRetryByItselfNeverRenewsASignIn() async {
    var returns = 0
    var credential = Self.credential()
    let manager = FeedItemsManager(sorting: nil, currentCredential: { credential }, rateLimitedUntil: { _, _ in nil }, connectionReturns: { returns }, fetchFn: { _, _, _, _, _ in .failure(.network(.notConnectedToInternet)) })
    await manager.reload()
    returns = 1
    #expect(manager.canRetryByItself)
    credential.replaceToken(.init(token: "placeholder-token", expiration: 3600, lastRefresh: Self.expired))
    #expect(!manager.canRetryByItself)

    let session = PostSession(account: nil, sort: .confidence)
    _ = session.commentsLoad.begin(connectionReturns: 0)
    session.finishLoading(.network(.notConnectedToInternet), showsAtOnce: true)
    #expect(session.canRetryByItself(as: Self.credential(), connectionReturns: 1))
    #expect(!session.canRetryByItself(as: credential, connectionReturns: 1))
    #expect(!session.canRetryByItself(as: .web("placeholder-cookie=1"), connectionReturns: 1))
    #expect(!session.canRetryByItself(as: nil, connectionReturns: 1))
  }

  @Test func aFeedDoesNotRetryAsAnotherAccount() async {
    var returns = 0
    var credential = Self.credential()
    let manager = FeedItemsManager(sorting: nil, currentCredential: { credential }, rateLimitedUntil: { _, _ in nil }, connectionReturns: { returns }, fetchFn: { _, _, _, _, _ in .failure(.network(.notConnectedToInternet)) })
    await manager.reload()
    returns = 1
    credential = Self.credential()
    #expect(!manager.canRetryByItself)
  }

  @Test func aPostRetriesOncePerReturnAndOnlyWithoutComments() {
    let credential = Self.credential()
    let session = PostSession(account: nil, sort: .confidence)
    _ = session.commentsLoad.begin(connectionReturns: 0)
    session.finishLoading(.network(.networkConnectionLost), showsAtOnce: true)
    #expect(!session.canRetryByItself(as: credential, connectionReturns: 0))
    #expect(session.canRetryByItself(as: credential, connectionReturns: 1))

    _ = session.commentsLoad.begin(connectionReturns: 1)
    #expect(!session.canRetryByItself(as: credential, connectionReturns: 1))
    session.finishLoading(.network(.networkConnectionLost), showsAtOnce: true)
    #expect(!session.canRetryByItself(as: credential, connectionReturns: 1))
  }

  @Test func aReturnBeforeAFeedTakesOverItsEarlyRequestIsNotLost() async {
    var returns = 0
    let credential = Self.credential()
    let opened = Date()
    let prefetch = FeedPrefetch(fetch: { _, _ in .failure(.network(.notConnectedToInternet)) }, credential: { credential }, isUnlocked: { true }, isInBackground: { false }, now: { opened }, sleep: { _ in try? await Task.sleep(for: .seconds(60)) }, connectionReturns: { returns })
    let feed = Feed.subreddit("apple"), settings = Defaults[.SubredditFeedDefSettings]
    let request = FeedPrefetch.Request(account: credential.authorizationID, feed: feed, sort: settings.initialSort(for: feed), limit: settings.chunkLoadSize)
    prefetch.start(for: .feed(Subreddit(name: "apple")))
    returns = 1
    var own = 0
    let manager = FeedItemsManager(sorting: request.sort, currentCredential: { credential }, rateLimitedUntil: { _, _ in nil }, returnsBeforeEarlyPage: { _, _, _ in prefetch.returnsBefore(request) }, connectionReturns: { returns }, fetchFn: { _, _, _, _, context in
      if context.opensFeed, let early = prefetch.take(request) {
        return await early.value.map { _ in Page(items: [], after: nil) }
      }
      own += 1
      return .failure(.network(.notConnectedToInternet))
    })
    await manager.loadIfNeeded()
    #expect(own == 0)
    #expect(manager.canRetryByItself)
    await manager.retryByItself()
    #expect(own == 1)
    #expect(!manager.canRetryByItself)
  }

  @Test func aReturnBeforeAPostTakesOverItsEarlyRequestIsNotLost() async {
    var returns = 0
    let credential = Self.credential()
    let opened = Date()
    let prefetch = PostCommentsPrefetch(fetch: { _, _, _ in .failure(.network(.notConnectedToInternet)) }, credential: { credential }, now: { opened }, sleep: { _ in try? await Task.sleep(for: .seconds(60)) }, connectionReturns: { returns })
    let request = prefetch.request(account: credential.authorizationID, postID: "abc", commentID: nil, sort: .confidence)
    prefetch.start(request, subreddit: "apple", credential: credential)
    returns = 1
    let session = PostSession(account: nil, sort: .confidence)
    _ = session.commentsLoad.begin(connectionReturns: returns)
    let result = await prefetch.take(request, for: session.commentsLoad)?.value
    session.finishLoading(result?.failure, showsAtOnce: true)
    #expect(session.canRetryByItself(as: credential, connectionReturns: returns))
  }

  #if targetEnvironment(macCatalyst)
    nonisolated static let hasWindows = Bundle.main.bundleURL.pathExtension == "app"
  #else
    nonisolated static let hasWindows = true
  #endif

  @Test(.enabled(if: hasWindows, "Catalyst needs an application host to create a UIWindow"), arguments: [ScenePhase.active, .inactive, .background])
  func onlyAnActiveScreenRetries(phase: ScenePhase) async throws {
    #if targetEnvironment(macCatalyst)
      let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
      let window = UIWindow(windowScene: scene)
    #else
      let window = UIWindow()
    #endif
    defer { window.isHidden = true }
    try #require(!ConnectionWatch.shared.isOffline && AppLock.shared.state == .unlocked)
    var retries = 0
    let screen = Color.red.retriesWhenConnectionReturns(if: { retries == 0 }, retry: { retries += 1 }).environment(\.scenePhase, phase)
    window.frame = CGRect(x: 0, y: 0, width: 200, height: 200)
    window.rootViewController = UIHostingController(rootView: screen)
    window.isHidden = false
    window.layoutIfNeeded()
    try await Task.sleep(for: .milliseconds(500))
    #expect(retries == (phase == .active ? 1 : 0))
  }
}
