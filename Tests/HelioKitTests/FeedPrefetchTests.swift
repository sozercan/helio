import Defaults
import Foundation
import Synchronization
import Testing
@testable import HelioKit

@MainActor
@Suite(.serialized)
struct FeedPrefetchTests {
  private final class Requests: Sendable {
    private let sent = Mutex<[(feed: Feed, credential: UUID)]>([])
    private let cancelled = Mutex<[Feed]>([])
    let firstSent = DispatchSemaphore(value: 0)

    var feeds: [Feed] {
      sent.withLock { $0.map(\.feed) }
    }

    var credentials: [UUID] {
      sent.withLock { $0.map(\.credential) }
    }

    var cancelledFeeds: [Feed] {
      cancelled.withLock { $0 }
    }

    func record(_ request: FeedPrefetch.Request, _ credential: RedditCredential) {
      sent.withLock { $0.append((request.feed, credential.id)) }
      firstSent.signal()
    }

    func recordCancelled(_ request: FeedPrefetch.Request) {
      cancelled.withLock { $0.append(request.feed) }
    }
  }

  private let account = RedditCredential(apiAppID: "placeholder-app-id", refreshToken: "placeholder-refresh-token", userName: "placeholder_user")
  private let router = Router(id: "first")

  private func prefetch(_ requests: Requests, credential: (@MainActor () -> RedditCredential?)? = nil, isUnlocked: @escaping @MainActor () -> Bool = { true }, isInBackground: @escaping @MainActor () -> Bool = { false }, now: @escaping () -> Date = { .now }) -> FeedPrefetch {
    let account = account
    return FeedPrefetch(fetch: { request, credential in
      requests.record(request, credential)
      return .success(Page(items: [], after: nil))
    }, credential: credential ?? { account }, isUnlocked: isUnlocked, isInBackground: isInBackground, now: now, sleep: { _ in try? await Task.sleep(for: .seconds(60)) })
  }

  private func hanging(_ requests: Requests) -> FeedPrefetch {
    let account = account
    return FeedPrefetch(fetch: { request, credential in
      requests.record(request, credential)
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(20))
      }
      requests.recordCancelled(request)
      return .failure(.cancelled)
    }, credential: { account }, isUnlocked: { true }, isInBackground: { false }, sleep: { _ in try? await Task.sleep(for: .seconds(60)) })
  }

  private func observe(_ router: Router, with prefetch: FeedPrefetch) {
    router.onOpen = { [weak router] in prefetch.start(for: $0, from: router!) }
    router.onPathChanged = { [weak router] in prefetch.pathChanged(of: router!) }
  }

  private func request(_ feed: Feed, account: RedditCredential? = nil, sort: SubListingSortOption? = nil, limit: Int? = nil, showAll: Bool = false) -> FeedPrefetch.Request {
    let settings = Defaults[.SubredditFeedDefSettings]
    return .init(account: (account ?? self.account).authorizationID, feed: feed, sort: sort ?? settings.initialSort(for: feed), limit: limit ?? settings.chunkLoadSize, showAll: showAll)
  }

  private func feed(_ name: String) -> NavEntry {
    .feed(Subreddit(name: name))
  }

  private func keepingSettings(_ body: () async -> Void) async {
    let saved = Defaults[.SubredditFeedDefSettings]
    await body()
    Defaults[.SubredditFeedDefSettings] = saved
  }

  @Test func openingAFeedSendsItsFirstPageOnceAndHandsItToTheScreen() async {
    let requests = Requests()
    let prefetch = prefetch(requests)
    prefetch.start(for: feed("apple"), from: router)
    prefetch.start(for: feed("Apple"), from: router)
    let task = prefetch.take(request(.subreddit("apple")))
    #expect(task != nil)
    _ = await task?.value
    #expect(requests.feeds == [.subreddit("apple")])
    #expect(prefetch.take(request(.subreddit("apple"))) == nil)
  }

  @Test func theRequestGoesOutWhileTheMainThreadIsBusy() {
    let requests = Requests()
    prefetch(requests).start(for: feed("apple"), from: router)
    #expect(requests.firstSent.wait(timeout: .now() + 30) == .success)
  }

  @Test func theRequestUsesTheSortLimitAndHiddenPostsSettingOfTheFeed() async {
    await keepingSettings {
      Defaults[.SubredditFeedDefSettings].preferredSort = .hot
      Defaults[.SubredditFeedDefSettings].perSubredditSort = true
      Defaults[.SubredditFeedDefSettings].subredditSorts[.subreddit("apple")] = .top(.week)
      Defaults[.SubredditFeedDefSettings].showHiddenPerSubreddit[.subreddit("apple")] = true
      Defaults[.SubredditFeedDefSettings].chunkLoadSize = 40
      let prefetch = prefetch(Requests())
      prefetch.start(for: feed("apple"), from: router)
      prefetch.start(for: .feed(Subreddit(.popular)), from: router)
      let apple = Feed.subreddit("apple")
      #expect(prefetch.take(request(apple, sort: .hot, limit: 40, showAll: true)) == nil)
      #expect(prefetch.take(request(apple, sort: .top(.week), limit: 25, showAll: true)) == nil)
      #expect(prefetch.take(request(apple, sort: .top(.week), limit: 40, showAll: false)) == nil)
      #expect(prefetch.take(request(apple, sort: .top(.week), limit: 40, showAll: true)) != nil)
      #expect(prefetch.take(request(.popular, sort: .hot, limit: 40)) != nil)
    }
  }

  @Test func theRequestStaysWithTheAccountThatOpenedTheFeed() async {
    let requests = Requests()
    var selected = account
    let prefetch = prefetch(requests, credential: { selected })
    prefetch.start(for: feed("apple"), from: router)
    selected = RedditCredential(apiAppID: "other-placeholder-app-id", refreshToken: "other-placeholder-refresh-token")
    #expect(prefetch.take(request(.subreddit("apple"), account: selected)) == nil)
    _ = await prefetch.take(request(.subreddit("apple")))?.value
    #expect(requests.credentials == [account.id])
  }

  @Test(arguments: [Route.feed(.forYou), .feed(.discover), .friends, .recentlyRead, .post(PostRef(Post(id: "abc", subreddit: "apple")))])
  func otherScreensDontPrefetch(route: Route) async {
    let requests = Requests()
    let prefetch = prefetch(requests)
    prefetch.start(for: NavEntry(route), from: router)
    await Task.yield()
    if case let .feed(feed) = route {
      #expect(prefetch.take(request(feed)) == nil)
    }
    #expect(requests.feeds.isEmpty)
  }

  @Test func nothingIsRequestedWhileTheAppIsLockedOrSignedOut() {
    let locked = prefetch(Requests(), isUnlocked: { false })
    locked.start(for: feed("apple"), from: router)
    #expect(locked.take(request(.subreddit("apple"))) == nil)
    let signedOut = prefetch(Requests(), credential: { RedditCredential() })
    signedOut.start(for: feed("apple"), from: router)
    #expect(signedOut.take(request(.subreddit("apple"))) == nil)
    let unnamed = RedditCredential(apiAppID: "placeholder-app-id", refreshToken: "placeholder-refresh-token")
    let withoutName = prefetch(Requests(), credential: { unnamed })
    withoutName.start(for: .feed(Subreddit(.saved)), from: router)
    #expect(withoutName.take(request(.saved, account: unnamed)) == nil)
  }

  @Test func aWindowRestoredInTheBackgroundRequestsNothing() {
    let requests = Requests()
    let prefetch = prefetch(requests, isInBackground: { true })
    observe(router, with: prefetch)
    router.showFeedRoot(feed("apple"))
    #expect(prefetch.take(request(.subreddit("apple"))) == nil)
    #expect(requests.feeds.isEmpty)
  }

  @Test func aResponseNoScreenTookExpires() {
    var now = Date(timeIntervalSince1970: 0)
    let prefetch = prefetch(Requests(), now: { now })
    prefetch.start(for: feed("apple"), from: router)
    now += FeedPrefetch.lifetime
    #expect(prefetch.take(request(.subreddit("apple"))) == nil)
  }

  @Test(.timeLimit(.minutes(5))) func leavingAFeedBeforeItsScreenExistsCancelsItsRequest() async throws {
    let requests = Requests()
    let prefetch = hanging(requests)
    observe(router, with: prefetch)
    router.firstSelected = feed("apple")
    router.firstSelected = feed("pics")
    while requests.cancelledFeeds.isEmpty {
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect(requests.cancelledFeeds == [.subreddit("apple")])
    #expect(prefetch.take(request(.subreddit("apple"))) == nil)
    let kept = prefetch.take(request(.subreddit("pics")))
    #expect(kept != nil)
    kept?.cancel()
  }

  @Test func twoWindowsKeepTheirOwnRequests() {
    let prefetch = hanging(Requests())
    let other = Router(id: "second")
    observe(router, with: prefetch)
    observe(other, with: prefetch)
    router.firstSelected = feed("apple")
    other.firstSelected = feed("pics")
    other.fullPath = []
    #expect(prefetch.take(request(.subreddit("pics"))) == nil)
    let kept = prefetch.take(request(.subreddit("apple")))
    #expect(kept != nil)
    kept?.cancel()
  }

  @Test func leavingAFeedInOneWindowKeepsTheRequestAnotherWindowWaitsFor() {
    let requests = Requests()
    let prefetch = hanging(requests)
    let other = Router(id: "second")
    observe(router, with: prefetch)
    observe(other, with: prefetch)
    router.firstSelected = feed("apple")
    other.firstSelected = feed("apple")
    other.fullPath = []
    let kept = prefetch.take(request(.subreddit("apple")))
    #expect(kept != nil && kept?.isCancelled == false)
    kept?.cancel()

    router.firstSelected = feed("pics")
    other.firstSelected = feed("pics")
    other.fullPath = []
    router.fullPath = []
    #expect(prefetch.take(request(.subreddit("pics"))) == nil)
  }

  @Test func aFeedThatKeptItsPostsIsNotRequestedAgain() {
    let prefetch = prefetch(Requests())
    let shown = feed("apple")
    let stack = NSObject()
    _ = shown.state(in: stack)
    prefetch.start(for: shown, from: router)
    #expect(prefetch.take(request(.subreddit("apple"))) == nil)
  }

  @Test(.timeLimit(.minutes(5))) func cancellingTheScreensLoadCancelsTheEarlyRequest() async {
    let requests = Requests()
    let prefetch = hanging(requests)
    prefetch.start(for: feed("apple"), from: router)
    let early = prefetch.take(request(.subreddit("apple")))
    let account = account
    let load = Task { await Subreddit(name: "apple").fetchPosts(surface: PostSurface(window: .current), account: account, prefetched: early) }
    load.cancel()
    #expect(await load.value.value == nil)
    #expect(requests.cancelledFeeds == [.subreddit("apple")])
  }

  @Test func everyWayOfOpeningAFeedReportsItOnce() {
    var opened: [NavEntry] = []
    func opens(_ expected: NavEntry?, _ action: () -> Void) {
      opened = []
      action()
      #expect(opened == [expected].compactMap(\.self))
    }
    router.onOpen = { opened.append($0) }
    let apple = feed("apple"), pics = feed("pics"), home = NavEntry.feed(Subreddit(.home))
    opens(apple) { router.firstSelected = apple }
    opens(nil) { router.firstSelected = feed("apple") }
    opens(pics) { router.navigateTo(pics) }
    opens(home) { router.showFeedRoot(home) }
    opens(nil) { router.showFeedRoot(.feed(Subreddit(.home))) }
    opens(nil) { router.showFeedRoot(apple, then: .post(Post(id: "p1", subreddit: "apple"))) }
    router.showsPostBesideFeed = true
    opens(pics) { router.open(pics, from: .feed) }
    opens(nil) { router.goBack() }
  }

  @Test func onlyTheLoadThatOpensAFeedMayTakeTheEarlyResponse() async {
    var opens: [Bool] = []
    var pages: [PageResult<RedditEntityType>] = [.failure(.status(500)), .success(Page(items: [.post(Post(id: "a", subreddit: "apple"))], after: "p2"))]
    let account = account
    let manager = FeedItemsManager(sorting: .best, currentCredential: { account }, rateLimitedUntil: { _, _ in nil }, fetchFn: { _, _, _, _, context in
      opens.append(context.opensFeed)
      return pages.isEmpty ? .success(Page(items: [], after: nil)) : pages.removeFirst()
    })
    await manager.loadIfNeeded()
    #expect(manager.displayMode == .error(.reload, .status(500)))
    await manager.loadIfNeeded()
    await manager.retry()
    await manager.loadMore()
    await manager.reload()
    await manager.reload(clearItems: true)
    #expect(opens == [true, false, false, false, false])
  }

  @Test func anEarlyRequestThatTimesOutShowsTheErrorAndReloadSendsItsOwn() async {
    let account = account
    let prefetch = FeedPrefetch(fetch: { _, _ in .failure(.network(.timedOut)) }, credential: { account }, isUnlocked: { true }, isInBackground: { false }, sleep: { _ in try? await Task.sleep(for: .seconds(60)) })
    prefetch.start(for: feed("apple"), from: router)
    var ownRequests = 0
    let manager = FeedItemsManager(sorting: request(.subreddit("apple")).sort, currentCredential: { account }, rateLimitedUntil: { _, _ in nil }, fetchFn: { _, sorting, _, _, context in
      let early = context.opensFeed ? prefetch.take(.init(account: context.credential.authorizationID, feed: .subreddit("apple"), sort: sorting ?? .best, limit: context.limit)) : nil
      if let early {
        return await early.value.map { _ in Page(items: [], after: nil) }
      }
      ownRequests += 1
      return .success(Page(items: [.post(Post(id: "a", subreddit: "apple"))], after: "p2"))
    })
    await manager.loadIfNeeded()
    #expect(manager.displayMode == .error(.reload, .network(.timedOut)))
    #expect(ownRequests == 0)
    await manager.retry()
    #expect(manager.displayMode == .items)
    #expect(ownRequests == 1)
  }

  @Test func aFeedShowsTheEarlyPageThatUsedUpTheRateLimit() async {
    let requests = Requests()
    let prefetch = prefetch(requests)
    prefetch.start(for: feed("apple"), from: router)
    let account = account
    let resetAt = Date(timeIntervalSinceNow: 600)
    func manager() -> FeedItemsManager {
      FeedItemsManager(
        sorting: request(.subreddit("apple")).sort,
        currentCredential: { account },
        rateLimitedUntil: { _, _ in resetAt },
        returnsBeforeEarlyPage: { prefetch.returnsBefore(.init(account: $2.authorizationID, feed: .subreddit("apple"), sort: $0 ?? .best, limit: $1)) },
        sleepUntil: { _ in try? await Task.sleep(for: .seconds(60)) },
        fetchFn: { _, sorting, _, _, context in
          let early = prefetch.take(.init(account: context.credential.authorizationID, feed: .subreddit("apple"), sort: sorting ?? .best, limit: context.limit))
          return await early?.value.map { _ in Page(items: [.post(Post(id: "a", subreddit: "apple"))], after: "p2") } ?? .failure(.status(500))
        },
      )
    }
    let opened = manager()
    await opened.loadIfNeeded()
    #expect(opened.displayMode == .items)
    #expect(opened.entities.count == 1)
    #expect(requests.feeds == [.subreddit("apple")])

    let later = manager()
    await later.loadIfNeeded()
    #expect(later.displayMode == .error(.reload, .rateLimited(until: resetAt)))
  }
}
