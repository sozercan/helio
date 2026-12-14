import Foundation
import Synchronization
import Testing
@testable import HelioKit

@MainActor
struct PostCommentsPrefetchTests {
  private final class Requests: Sendable {
    private let sent = Mutex<[(subreddit: String, request: PostCommentsPrefetch.Request)]>([])
    let firstSent = DispatchSemaphore(value: 0)

    var count: Int {
      sent.withLock { $0.count }
    }

    var subreddits: [String] {
      sent.withLock { $0.map(\.subreddit) }
    }

    func record(_ subreddit: String, _ request: PostCommentsPrefetch.Request) {
      sent.withLock { $0.append((subreddit, request)) }
      firstSent.signal()
    }
  }

  private let account = UUID()

  private func prefetch(_ requests: Requests, now: @escaping () -> Date = { .now }) -> PostCommentsPrefetch {
    let account = account
    return PostCommentsPrefetch(fetch: { subreddit, request in
      requests.record(subreddit, request)
      return nil
    }, account: { account }, now: now)
  }

  private func post(_ id: String = "abc") -> Post {
    Post(id: id, subID: "apple")
  }

  @Test func openingAPostSendsItsCommentsRequestOnceAndHandsItToThePage() async {
    let requests = Requests()
    let prefetch = prefetch(requests)
    let opened = post()
    prefetch.start(for: .reddit(.post(opened)))
    prefetch.start(for: .reddit(.post(opened)))
    let request = prefetch.request(postID: opened.id, commentID: nil, sort: PostView.initialSort(for: opened))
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
    prefetch.start(for: .reddit(.postHighlighted(opened, "c1")))
    #expect(prefetch.take(prefetch.request(postID: opened.id, commentID: nil, sort: sort)) == nil)
    #expect(prefetch.take(prefetch.request(postID: opened.id, commentID: "c1", sort: sort)) != nil)
  }

  @Test func aPageAskingForAnotherSortOrAccountLoadsItsOwn() {
    let requests = Requests()
    let prefetch = prefetch(requests)
    let opened = post()
    let sort = PostView.initialSort(for: opened)
    prefetch.start(for: .reddit(.post(opened)))
    let other = CommentSortOption.allCases.first { $0 != sort } ?? sort
    #expect(prefetch.take(prefetch.request(postID: opened.id, commentID: nil, sort: other)) == nil)
    #expect(prefetch.take(.init(account: UUID(), postID: opened.id, commentID: nil, sort: sort)) == nil)
    #expect(prefetch.take(prefetch.request(postID: opened.id, commentID: nil, sort: sort)) != nil)
  }

  @Test func aResponseNoPageTookExpires() {
    let requests = Requests()
    var now = Date(timeIntervalSince1970: 0)
    let prefetch = prefetch(requests, now: { now })
    let opened = post()
    prefetch.start(for: .reddit(.post(opened)))
    now += PostCommentsPrefetch.lifetime
    #expect(prefetch.take(prefetch.request(postID: opened.id, commentID: nil, sort: PostView.initialSort(for: opened))) == nil)
  }

  @Test func otherScreensDontPrefetch() {
    let requests = Requests()
    let prefetch = prefetch(requests)
    prefetch.start(for: .reddit(.subFeed(Subreddit(id: "apple"))))
    prefetch.start(for: .reddit(.user(User(id: "someone"))))
    #expect(requests.subreddits.isEmpty)
  }

  @Test func theRequestGoesOutWhileTheMainThreadIsBusy() {
    let requests = Requests()
    let prefetch = prefetch(requests)
    prefetch.start(for: .reddit(.post(post())))
    #expect(requests.firstSent.wait(timeout: .now() + 5) == .success)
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
}
