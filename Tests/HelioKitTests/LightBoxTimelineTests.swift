import Defaults
import Foundation
import Testing
@testable import HelioKit

@MainActor
struct LightBoxTimelineTests {
  private final class Feed: FeedPostsSource {
    var feedPosts: [Post]
    var revealed: [String] = []
    init(_ posts: [Post]) {
      feedPosts = posts
    }

    func reveal(_ postID: String) {
      revealed.append(postID)
    }
  }

  private func post(_ id: String, image: Bool = true, video: Bool = false, over18: Bool = false, spoiler: Bool = false) throws -> Post {
    var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    json["id"] = id
    json["name"] = "t3_\(id)"
    json["title"] = "Post \(id)"
    json["over_18"] = over18
    json["spoiler"] = spoiler
    json["url"] = image ? "https://i.redd.it/\(id).jpg" : "https://example.com/\(id)"
    json["domain"] = image ? "i.redd.it" : "example.com"
    json["preview"] = image ? ["images": [["source": ["url": "https://preview.redd.it/\(id).jpg", "width": 800, "height": 600]]]] : NSNull()
    if video {
      json["url"] = "https://v.redd.it/\(id)"
      json["domain"] = "v.redd.it"
      json["preview"] = ["reddit_video_preview": ["hls_url": "https://v.redd.it/\(id)/HLSPlaylist.m3u8", "width": 640, "height": 360]]
    }
    let data = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
    return Post(data: data, contentWidth: 400, theme: defaultTheme, fetchAvatar: false, fetchLinkMetadata: false)
  }

  private func own(_ post: Post, entity: Post? = nil) throws -> [LightBoxPage] {
    guard case let .imgs(images)? = post.helioData?.extractedMedia else {
      Issue.record("expected an image post")
      return []
    }
    return LightBoxPost(key: "opened", title: post.data?.title, entity: entity).pages(images)
  }

  @Test func goesOnThroughTheFeedsOtherImagePosts() throws {
    let first = try post("a")
    let text = try post("b", image: false)
    let nsfw = try post("c", over18: true)
    let spoiler = try post("s", spoiler: true)
    let last = try post("d")
    let feed = Feed([first, text, nsfw, spoiler, last])
    let blurred = CachedDefaults[.PostLinkDefSettings].blurNSFW

    let timeline = try LightBoxTimeline.around(last.helioData, in: feed, own: own(last), start: 0)
    let titles = timeline.pages.map(\.post.title)
    #expect(titles == (blurred ? ["Post a", "Post d"] : ["Post a", "Post c", "Post s", "Post d"]))
    #expect(timeline.pages[timeline.start].post.title == "Post d")
    #expect(timeline.pages[timeline.start].post.key == "opened")
    #expect(timeline.pages.map(\.post.feedID) == (blurred ? ["a", "d"] : ["a", "c", "s", "d"]))
    #expect(timeline.pages.map { $0.post.entity?.id } == (blurred ? ["a", "d"] : ["a", "c", "s", "d"]))
    #expect(timeline.pages[timeline.start].post.entity === last)
    #expect(timeline.pages[0].post.entity === first)
    timeline.reveal?("a")
    #expect(feed.revealed == ["a"])
  }

  @Test func goesOnToTheImagesOfCrossposts() throws {
    let first = try post("a")
    let original = try post("o")
    var data = try #require(try post("x").data)
    data.crosspost_parent_list = try [#require(original.data)]
    let crosspost = Post(data: data, contentWidth: 400, theme: defaultTheme, fetchAvatar: false, fetchLinkMetadata: false)
    let timeline = try LightBoxTimeline.around(first.helioData, in: Feed([first, crosspost]), own: own(first), start: 0)
    #expect(timeline.pages.map(\.post.title) == ["Post a", "Post x"])
    #expect(timeline.pages.last?.media.image?.url.absoluteString == "https://i.redd.it/o.jpg")
    #expect(timeline.pages.last?.post.entity === crosspost)
  }

  @Test func skipsWhatTheListingBlurs() throws {
    let posts = Defaults[.PostLinkDefSettings], feeds = Defaults[.SubredditFeedDefSettings]
    defer {
      Defaults[.PostLinkDefSettings] = posts
      Defaults[.SubredditFeedDefSettings] = feeds
    }
    Defaults[.PostLinkDefSettings].blurNSFW = false
    Defaults[.SubredditFeedDefSettings].blurNSFWPerSubreddit[.subreddit("listing")] = true
    let first = try post("a")
    let data = try #require(try post("n", over18: true).data)
    let listed = Post(data: data, layoutScope: .feed(.subreddit("listing")), contentWidth: 400, theme: defaultTheme, fetchAvatar: false, fetchLinkMetadata: false)
    let elsewhere = Post(data: data, layoutScope: .feed(.home), contentWidth: 400, theme: defaultTheme, fetchAvatar: false, fetchLinkMetadata: false)
    #expect(try LightBoxTimeline.around(first.helioData, in: Feed([first, listed]), own: own(first), start: 0).pages.count == 1)
    #expect(try LightBoxTimeline.around(first.helioData, in: Feed([first, elsewhere]), own: own(first), start: 0).pages.count == 2)
  }

  @Test func goesOnToTheFeedsVideosToo() throws {
    let image = try post("a")
    let video = try post("v", image: false, video: true)
    let timeline = try LightBoxTimeline.around(image.helioData, in: Feed([image, video]), own: own(image), start: 0)
    #expect(timeline.pages.map(\.post.title) == ["Post a", "Post v"])
    #expect(timeline.pages[0].post.entity === image)
    #expect(timeline.pages[1].post.entity === video)
    guard case let .video(shared, holder) = timeline.pages[1].media else {
      Issue.record("expected a video page")
      return
    }
    #expect(shared.url.absoluteString == "https://v.redd.it/v/HLSPlaylist.m3u8")
    #expect(holder == nil)
    #expect(timeline.pages[1].media.isScrubbable)
    #expect(!timeline.pages[0].media.isScrubbable)
  }

  @Test func showsOnlyItsOwnImagesOutsideTheFeed() throws {
    let listed = try post("a")
    let unlisted = try post("e")
    let pages = try own(unlisted, entity: unlisted)

    let alone = LightBoxTimeline.around(unlisted.helioData, in: Feed([listed]), own: pages, start: 0)
    #expect(alone.pages.map(\.post.title) == ["Post e"])
    #expect(alone.pages.allSatisfy { $0.post.entity === unlisted })
    let page = LightBoxTimeline.around(unlisted.helioData, in: nil, own: pages, start: 0)
    #expect(page.pages.count == 1)
    #expect(page.start == 0)
    #expect(page.pages.allSatisfy { $0.post.entity === unlisted })
  }
}
