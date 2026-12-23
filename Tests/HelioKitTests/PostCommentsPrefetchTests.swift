import Foundation
import Synchronization
import Testing
@testable import HelioKit

private func signalWhenCancelled(_ signal: AsyncStream<Void>.Continuation) async {
  while !Task.isCancelled {
    try? await Task.sleep(for: .milliseconds(20))
  }
  signal.yield()
}

@MainActor
struct PostCommentsPrefetchTests {
  private final class Requests: Sendable {
    struct Sent {
      let subreddit: String?
      let credential: UUID?
    }

    private let sent = Mutex<[Sent]>([])
    let firstSent = DispatchSemaphore(value: 0)

    var count: Int {
      sent.withLock { $0.count }
    }

    var subreddits: [String?] {
      sent.withLock { $0.map(\.subreddit) }
    }

    var credentials: [UUID?] {
      sent.withLock { $0.map(\.credential) }
    }

    func record(_ subreddit: String?, _ request: PostCommentsPrefetch.Request, _ credential: RedditCredential?) {
      sent.withLock { $0.append(Sent(subreddit: subreddit, credential: credential?.id)) }
      firstSent.signal()
    }
  }

  private let account = RedditCredential(apiAppID: "placeholder-app-id", refreshToken: "placeholder-refresh-token")

  private func prefetch(_ requests: Requests, now: @escaping () -> Date = { .now }) -> PostCommentsPrefetch {
    let account = account
    return PostCommentsPrefetch(fetch: { subreddit, request, credential in
      requests.record(subreddit, request, credential)
      return .failed
    }, credential: { account }, now: now, sleep: { _ in try? await Task.sleep(for: .seconds(60)) })
  }

  private func post(_ id: String = "abc") -> Post {
    Post(id: id, subreddit: "apple")
  }

  @Test func openingAPostSendsItsCommentsRequestOnceAndHandsItToThePage() async {
    let requests = Requests()
    let prefetch = prefetch(requests)
    let opened = post()
    prefetch.start(for: .reddit(.post(opened)))
    prefetch.start(for: .reddit(.post(opened)))
    let request = prefetch.request(account: account.authorizationID, postID: opened.id, commentID: nil, sort: PostView.initialSort(for: opened))
    let task = prefetch.take(request)
    #expect(task != nil)
    _ = await task?.value
    #expect(requests.count == 1)
    #expect(requests.subreddits == ["apple"])
    #expect(prefetch.take(request) == nil)
  }

  @Test func aLinkedCommentIsPartOfTheRequest() {
    let requests = Requests()
    let prefetch = prefetch(requests)
    let opened = post()
    let sort = PostView.initialSort(for: opened)
    prefetch.start(for: .reddit(.postHighlighted(opened, ThingID(.comment, "c1"))))
    #expect(prefetch.take(prefetch.request(account: account.authorizationID, postID: opened.id, commentID: nil, sort: sort)) == nil)
    #expect(prefetch.take(prefetch.request(account: account.authorizationID, postID: opened.id, commentID: ThingID(.comment, "c1"), sort: sort)) != nil)
  }

  @Test func aPageAskingForAnotherSortOrAccountLoadsItsOwn() {
    let requests = Requests()
    let prefetch = prefetch(requests)
    let opened = post()
    let sort = PostView.initialSort(for: opened)
    prefetch.start(for: .reddit(.post(opened)))
    let other = CommentSortOption.allCases.first { $0 != sort } ?? sort
    #expect(prefetch.take(prefetch.request(account: account.authorizationID, postID: opened.id, commentID: nil, sort: other)) == nil)
    let otherAccount = RedditCredential(apiAppID: "other-placeholder-app-id", refreshToken: "other-placeholder-refresh-token")
    #expect(prefetch.take(.init(account: otherAccount.authorizationID, postID: opened.id, commentID: nil, sort: sort)) == nil)
    #expect(prefetch.take(prefetch.request(account: account.authorizationID, postID: opened.id, commentID: nil, sort: sort)) != nil)
  }

  @Test func aResponseNoPageTookExpires() {
    let requests = Requests()
    var now = Date(timeIntervalSince1970: 0)
    let prefetch = prefetch(requests, now: { now })
    let opened = post()
    prefetch.start(for: .reddit(.post(opened)))
    now += PostCommentsPrefetch.lifetime
    #expect(prefetch.take(prefetch.request(account: account.authorizationID, postID: opened.id, commentID: nil, sort: PostView.initialSort(for: opened))) == nil)
  }

  @Test func otherScreensDontPrefetch() {
    let requests = Requests()
    let prefetch = prefetch(requests)
    prefetch.start(for: .reddit(.subFeed(Subreddit(name: "apple"))))
    prefetch.start(for: .reddit(.user(User(name: "someone"))))
    #expect(requests.subreddits.isEmpty)
  }

  @Test func theRequestGoesOutWhileTheMainThreadIsBusy() {
    let requests = Requests()
    let prefetch = prefetch(requests)
    prefetch.start(for: .reddit(.post(post())))
    #expect(requests.firstSent.wait(timeout: .now() + 30) == .success)
  }

  @Test func theRequestStaysWithTheAccountThatOpenedThePost() async {
    let requests = Requests()
    var selected = account
    let prefetch = PostCommentsPrefetch(fetch: { subreddit, request, credential in
      requests.record(subreddit, request, credential)
      return .failed
    }, credential: { selected }, sleep: { _ in try? await Task.sleep(for: .seconds(60)) })
    let opened = post()
    let sort = PostView.initialSort(for: opened)
    prefetch.start(for: .reddit(.post(opened)))
    let first = account
    selected = RedditCredential(apiAppID: "other-placeholder-app-id", refreshToken: "other-placeholder-refresh-token")
    #expect(prefetch.take(prefetch.request(account: selected.authorizationID, postID: opened.id, commentID: nil, sort: sort)) == nil)
    let task = prefetch.take(.init(account: first.authorizationID, postID: opened.id, commentID: nil, sort: sort))
    #expect(task != nil)
    _ = await task?.value
    #expect(requests.credentials == [first.id])
  }

  @Test(.timeLimit(.minutes(5))) func aResponseNoPageTakesIsDroppedAndItsRequestCancelled() async {
    let (cancelled, signal) = AsyncStream.makeStream(of: Void.self)
    let account = account
    let prefetch = PostCommentsPrefetch(fetch: { _, _, _ in
      await signalWhenCancelled(signal)
      return .failed
    }, credential: { account }, sleep: { _ in })
    let opened = post()
    prefetch.start(for: .reddit(.post(opened)))
    var iterator = cancelled.makeAsyncIterator()
    _ = await iterator.next()
    #expect(prefetch.take(prefetch.request(account: account.authorizationID, postID: opened.id, commentID: nil, sort: PostView.initialSort(for: opened))) == nil)
  }

  @Test(.timeLimit(.minutes(5))) func anExpiredResponseIsCancelledWhenAPageAsksForIt() async {
    let (cancelled, signal) = AsyncStream.makeStream(of: Void.self)
    let account = account
    var now = Date(timeIntervalSince1970: 0)
    let prefetch = PostCommentsPrefetch(fetch: { _, _, _ in
      await signalWhenCancelled(signal)
      return .failed
    }, credential: { account }, now: { now }, sleep: { _ in try? await Task.sleep(for: .seconds(60)) })
    let opened = post()
    prefetch.start(for: .reddit(.post(opened)))
    now += PostCommentsPrefetch.lifetime
    #expect(prefetch.take(prefetch.request(account: account.authorizationID, postID: opened.id, commentID: nil, sort: PostView.initialSort(for: opened))) == nil)
    var iterator = cancelled.makeAsyncIterator()
    _ = await iterator.next()
  }

  @Test func withoutASignedInAccountNothingIsPrefetched() {
    let requests = Requests()
    let prefetch = PostCommentsPrefetch(fetch: { subreddit, request, credential in
      requests.record(subreddit, request, credential)
      return .failed
    }, credential: { nil })
    prefetch.start(for: .reddit(.post(post())))
    prefetch.start(for: .reddit(.post(post("p2"))))
    #expect(requests.subreddits.isEmpty)
  }

  @Test func theRouterReportsEveryPostItOpens() {
    let router = Router(id: "test")
    var opened: [Router.NavDest] = []
    router.onOpen = { opened.append($0) }
    let first = Router.NavDest.reddit(.post(post("p1")))
    let second = Router.NavDest.reddit(.post(post("p2")))
    router.navigateTo(first)
    router.openAdjacentPost(second)
    #expect(opened == [first, second])
  }

  @Test func reselectingAPostAlreadyOnScreenSendsNothing() {
    let router = Router(id: "test")
    router.firstSelected = .reddit(.subFeed(Subreddit(name: "apple")))
    router.showsPostBesideFeed = true
    var opened: [Router.NavDest] = []
    router.onOpen = { opened.append($0) }
    let shown = Router.NavDest.reddit(.post(post("p1")))
    router.navigateTo(shown, from: .feed)
    router.navigateTo(shown, from: .feed)
    router.openAdjacentPost(shown)
    #expect(opened == [shown])
  }
}
