import Testing
@testable import HelioKit

@MainActor
struct PostSubredditTests {
  private let data = PostData.fixture(id: "abc", subreddit: "apple")

  @Test(arguments: [Feed.home, .popular, .all, .saved]) func aPostKnowsItsCommunityWhereverItWasListed(feed: Feed) {
    let post = Post(data: data, sub: Subreddit(feed), contentWidth: 400)
    #expect(post.subreddit.feed == .subreddit("apple"))
    #expect(post.helioData?.layoutScope == .feed(feed))
  }

  @Test func aPostInItsOwnFeedSharesTheFeedsSubreddit() {
    let apple = Subreddit(name: "Apple")
    let post = Post(data: data, sub: apple, contentWidth: 400)
    #expect(post.subreddit === apple)
  }

  @Test func aPostListedOutsideAFeedUsesItsSubredditsLayout() throws {
    let post = Post(data: data, contentWidth: 400)
    var settings = SubredditFeedDefSettings()
    settings.layouts[.subreddit("Apple")] = .compact
    #expect(try settings.layout(for: #require(post.helioData).layoutScope, compactByDefault: false) == .compact)
  }

  @Test func searchResultsIgnoreTheLayoutOfAll() throws {
    let post = Post(data: data, sub: Subreddit(.all), layoutScope: .standard, contentWidth: 400)
    var settings = SubredditFeedDefSettings()
    settings.layouts[.all] = .compact
    settings.layouts[.subreddit("apple")] = .compact
    #expect(try settings.layout(for: #require(post.helioData).layoutScope, compactByDefault: false) == .large)
  }

  @Test func aPostOpenedByIDAlwaysHasASubreddit() {
    #expect(Post(id: "abc", subreddit: "apple").subreddit.feed == .subreddit("apple"))
    #expect(Post(id: "abc", subreddit: nil).subreddit.feed == .all)
  }
}
