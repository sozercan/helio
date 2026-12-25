import Defaults
import Foundation
import Nuke
import Testing
import YouTubePlayerKit
@testable import HelioKit

@MainActor
struct RelayoutTests {
  private func post() throws -> Post {
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as! [String: Any]
    json["url"] = "https://i.redd.it/abc.jpg"
    json["preview"] = ["images": [["source": ["url": "https://preview.redd.it/abc.jpg?s=sig", "width": 1000, "height": 500]]]]
    let data = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
    let post = Post(id: data.id)
    post.data = data
    return post
  }

  private var theme: HelioTheme {
    InMemoryTheme.shared.currentTheme
  }

  @Test func contentWidthIsTheColumnMinusPaddingOnEveryDevice() {
    let padding = (theme.postLinks.theme.innerPadding.horizontal + theme.postLinks.theme.outerHPadding) * 2
    #expect(abs(getPostContentWidth(contentWidth: 800, theme: theme) - (800 - padding)) < 0.5)
  }

  @Test func relayoutResizesMediaForANewColumnWidth() throws {
    let post = try post()
    post.setupHelioData(contentWidth: 400, theme: theme, fetchAvatar: false)
    let narrow = try #require(post.helioData?.postDimensions)
    #expect(abs(narrow.contentWidth - getPostContentWidth(contentWidth: 400, theme: theme)) < 0.5)

    post.relayout(contentWidth: 900, theme: theme)
    let wide = try #require(post.helioData?.postDimensions)
    #expect(abs(wide.contentWidth - getPostContentWidth(contentWidth: 900, theme: theme)) < 0.5)
    #expect((wide.mediaSize?.height ?? 0) > (narrow.mediaSize?.height ?? 0))
  }

  @Test func compactRowsGiveTitlesTheFullLineAtAccessibilitySizes() throws {
    let post = try post()
    post.setupHelioData(contentWidth: 400, theme: theme, fetchAvatar: false)
    let regular = getPostDimensions(post: post, helioData: post.helioData, surface: .fixture(400), rawTheme: theme, compact: true, dynamicTypeSize: .large)
    let huge = getPostDimensions(post: post, helioData: post.helioData, surface: .fixture(400), rawTheme: theme, compact: true, dynamicTypeSize: .accessibility3)
    let thumb = try #require(regular.mediaSize)

    #expect(!regular.compactMediaBelowTitle)
    #expect(huge.compactMediaBelowTitle)
    #expect(huge.titleSize.width > regular.titleSize.width + thumb.width)
    #expect(huge.size.height >= huge.titleSize.height + thumb.height)
  }

  @Test func relayoutKeepsLinkPreviews() throws {
    var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    json["url"] = "https://example.com/article"
    json["domain"] = "example.com"
    let data = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
    let post = Post(id: data.id)
    post.data = data
    post.setupHelioData(contentWidth: 400, theme: theme, fetchAvatar: false)
    guard case let .link(before) = post.helioData?.extractedMedia else { Issue.record("expected a link")
      return
    }

    post.relayout(contentWidth: 900, theme: theme)
    guard case let .link(after) = post.helioData?.extractedMedia else { Issue.record("expected a link")
      return
    }
    #expect(after === before)
    #expect(post.helioData?.surface?.width == 900)
  }

  @Test func relayoutKeepsEmbeddedReposts() throws {
    var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    json["crosspost_parent_list"] = try [JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData))]
    let data = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
    let post = Post(id: data.id)
    post.data = data
    post.setupHelioData(contentWidth: 400, theme: theme, fetchAvatar: false)
    let before = try #require(post.helioData?.crosspostOriginal)

    post.relayout(contentWidth: 900, theme: theme)
    let after = try #require(post.helioData?.crosspostOriginal)
    #expect(after === before)
    #expect(after.helioData?.surface?.width == 900)
  }

  @Test func thePostPageRebuildsTheCrosspostAfterARefresh() throws {
    var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    json["crosspost_parent_list"] = try [JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData))]
    let data = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
    let post = Post(id: data.id)
    post.data = data
    post.setupHelioData(contentWidth: 400, theme: theme, fetchAvatar: false)
    let before = try #require(post.pageLayout(on: .fixture(900), theme: theme)?.crosspostOriginal)

    post.setupHelioData(contentWidth: 400, theme: theme, fetchAvatar: false)
    let after = try #require(post.pageLayout(on: .fixture(900), theme: theme)?.crosspostOriginal)
    #expect(after !== before)
  }

  @Test func resizingThePostPageKeepsChangesMadeToTheCrosspostOriginal() throws {
    var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    json["crosspost_parent_list"] = try [JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData))]
    let data = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
    let post = Post(id: data.id)
    post.data = data
    post.setupHelioData(contentWidth: 400, theme: theme, fetchAvatar: false)
    let original = try #require(post.pageLayout(on: .fixture(900), theme: theme)?.crosspostOriginal)
    original.data?.saved = true

    let resized = try #require(post.pageLayout(on: .fixture(700), theme: theme)?.crosspostOriginal)
    #expect(resized.data?.saved == true)
  }

  @Test func relayoutKeepsTheYouTubePlayerAndResizesItsThumbnail() throws {
    var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    json["media"] = ["type": "youtube.com", "oembed": ["html": "<iframe src=\"https://www.youtube.com/embed/dQw4w9WgXcQ?feature=oembed\"></iframe>"]]
    let data = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
    let post = Post(id: data.id)
    post.data = data
    post.setupHelioData(contentWidth: 400, theme: theme, fetchAvatar: false)
    guard case let .yt(before) = post.helioData?.extractedMedia else { Issue.record("expected youtube")
      return
    }

    post.relayout(contentWidth: 900, theme: theme)
    guard case let .yt(after) = post.helioData?.extractedMedia else { Issue.record("expected youtube")
      return
    }
    #expect(after.player === before.player)
    #expect(after.thumbnailRequest.processors.map(\.identifier) != before.thumbnailRequest.processors.map(\.identifier))
  }

  private func tallImagePost() throws -> Post {
    var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    let sizes: [[String: Any]] = [108, 216, 320, 640, 960, 1080].map { ["url": "https://preview.redd.it/tall.jpg?width=\($0)&s=sig", "width": $0, "height": $0 * 3 / 2] }
    json["url"] = "https://i.redd.it/tall.jpg"
    json["preview"] = ["images": [["source": ["url": "https://preview.redd.it/tall.jpg?s=sig", "width": 3000, "height": 4500], "resolutions": sizes]]]
    let post = Post(id: "tall")
    post.data = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
    return post
  }

  private func fetchedURL(_ media: MediaExtractedType?) -> URL? {
    guard case let .imgs(images) = media else { return nil }
    return images.first?.request.url
  }

  @Test func removingTheHeightCapFetchesASharperImage() throws {
    let post = try tallImagePost()
    let capped = PostSurface(width: 2000, windowHeight: 300, displayScale: 3, capsMediaHeight: true)
    let uncapped = PostSurface(width: 2000, windowHeight: 300, displayScale: 3, capsMediaHeight: false)

    post.setupHelioData(surface: capped, theme: theme, fetchAvatar: false)
    #expect(fetchedURL(post.helioData?.extractedMedia)?.host() == "preview.redd.it")
    #expect(fetchedURL(post.pageLayout(on: capped, theme: theme)?.media)?.host() == "preview.redd.it")

    #expect(fetchedURL(post.pageLayout(on: uncapped, theme: theme)?.media)?.host() == "i.redd.it")
    post.relayout(on: uncapped, theme: theme)
    #expect(fetchedURL(post.helioData?.extractedMedia)?.host() == "i.redd.it")
  }

  @Test func movingToASharperDisplayFetchesASharperImage() throws {
    let post = try tallImagePost()
    let standard = PostSurface.fixture(500, displayScale: 1)
    let retina = PostSurface.fixture(500, displayScale: 2)
    func width(_ media: MediaExtractedType?) throws -> Int {
      let url = try #require(fetchedURL(media))
      let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
      return try #require(items?.first { $0.name == "width" }?.value.flatMap(Int.init))
    }

    post.setupHelioData(surface: standard, theme: theme, fetchAvatar: false)
    let before = try width(post.helioData?.extractedMedia)
    #expect(try width(post.pageLayout(on: standard, theme: theme)?.media) == before)

    #expect(try width(post.pageLayout(on: retina, theme: theme)?.media) > before)
    post.relayout(on: retina, theme: theme)
    #expect(try width(post.helioData?.extractedMedia) > before)
  }

  @Test func relayoutForAnotherPresentationRecomputes() throws {
    let post = try post()
    post.setupHelioData(contentWidth: 400, theme: theme, fetchAvatar: false)
    post.relayout(on: PostSurface(width: 400, windowHeight: 844, secondary: true), theme: theme)
    let embedded = try #require(post.helioData?.postDimensions)
    #expect(abs(embedded.contentWidth - getPostContentWidth(contentWidth: 400, secondary: true, theme: theme)) < 0.5)
  }

  @Test func imagesWithoutDimensionsIgnoreTheCachedLayout() throws {
    var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    json["url"] = "https://i.redd.it/abc.jpg"
    json["preview"] = nil
    let data = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
    let post = Post(id: data.id)
    post.data = data
    post.setupHelioData(contentWidth: 400, theme: theme, fetchAvatar: false)
    let fresh = try #require(post.helioData?.postDimensions.mediaSize)

    post.helioData?.postDimensions.mediaSize = CGSize(width: 1000, height: 100)
    post.relayout(contentWidth: 401, theme: theme)
    let relaid = try #require(post.helioData?.postDimensions.mediaSize)
    #expect(abs(relaid.height - (fresh.height + 1)) < 0.5)
  }

  @Test func refreshingAnOpenPostKeepsItsRowsLayout() async throws {
    let post = try post()
    post.setupHelioData(surface: .fixture(400, windowHeight: 120), theme: theme, fetchAvatar: false)
    let row = try #require(post.helioData?.postDimensions)
    #expect(row.mediaSize?.height == 120)
    let listing = try JSONSerialization.jsonObject(with: JSONEncoder().encode(#require(post.data)))
    let answer = try JSONSerialization.data(withJSONObject: [
      ["kind": "Listing", "data": ["children": [["kind": "t3", "data": listing]]]],
      ["kind": "Listing", "data": ["children": [Any]()]],
    ])
    let response = try JSONDecoder().decode(RedditAPI.FetchPostCommentsResponse.self, from: answer)
    let account = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant")
    let result = await post.refreshPost(account: account, surface: .fixture(900, windowHeight: 1200), prefetched: Task { .success(response) })
    guard case .success = result else {
      Issue.record("expected comments")
      return
    }
    #expect(post.helioData?.surface == .fixture(400, windowHeight: 120))
    #expect(post.helioData?.postDimensions.mediaSize == row.mediaSize)
  }

  @Test func relayoutAtTheSameWidthKeepsTheExistingLayout() throws {
    let post = try post()
    post.setupHelioData(contentWidth: 400, theme: theme, fetchAvatar: false)
    post.helioData?.postDimensions = .zero
    post.relayout(contentWidth: 400, theme: theme)
    #expect(post.helioData?.postDimensions == .zero)
  }

  @Test func thePostPageLaysOutApartFromItsFeedRow() throws {
    let post = try post()
    post.setupHelioData(contentWidth: 400, theme: theme, fetchAvatar: false)
    let row = try #require(post.helioData?.postDimensions)

    let page = try #require(post.pageLayout(on: .fixture(900), theme: theme))
    #expect(post.helioData?.postDimensions == row)
    #expect(post.helioData?.surface?.width == 400)
    #expect((page.mediaSize?.width ?? 0) > (row.mediaSize?.width ?? 0))
    guard case let .imgs(pageImages) = page.media, case let .imgs(rowImages) = post.helioData?.extractedMediaForcedNormal else {
      Issue.record("expected images")
      return
    }
    #expect(pageImages.flatMap { $0.request.processors.map(\.identifier) } != rowImages.flatMap { $0.request.processors.map(\.identifier) })
  }

  @Test func thePostPageKeepsItsLayoutWhenTheRowRelayouts() throws {
    let post = try post()
    post.setupHelioData(contentWidth: 400, theme: theme, fetchAvatar: false)
    let first = try #require(post.pageLayout(on: .fixture(900), theme: theme))

    post.relayout(contentWidth: 500, theme: theme)
    let second = try #require(post.pageLayout(on: .fixture(900), theme: theme))
    #expect(second.key == first.key)
    #expect(second.mediaSize == first.mediaSize)
    #expect(post.helioData?.surface?.width == 500)
  }

  @Test func eachPostPageHasItsOwnYouTubePlayer() throws {
    let post = try post()
    post.setupHelioData(contentWidth: 400, theme: theme, fetchAvatar: false)
    let rowPlayer = YouTubePlayer(source: .video(id: "abc"))
    let thumbnail = try #require(URL(string: "https://i.ytimg.com/vi/abc/hqdefault.jpg"))
    post.helioData?.extractedMediaForcedNormal = .yt(YTMediaExtracted(videoID: "abc", size: .widescreen, thumbnailURL: thumbnail, thumbnailRequest: ImageRequest(url: thumbnail), player: rowPlayer, author: "", authorURL: thumbnail))
    let page = PageYouTubePlayer()
    let otherPage = PageYouTubePlayer()
    func player(_ owner: PageYouTubePlayer, width: Double) throws -> YouTubePlayer? {
      let media = try #require(post.pageLayout(on: .fixture(width), theme: theme)?.media)
      guard case let .yt(video) = owner.owning(media) else { return nil }
      return video.player
    }
    let wide = try #require(try player(page, width: 900))
    let narrow = try #require(try player(page, width: 600))
    let other = try #require(try player(otherPage, width: 900))
    #expect(wide !== rowPlayer)
    #expect(other !== wide)
    #expect(narrow === wide)
  }

  @Test func thePostPageFollowsItsColumn() throws {
    let post = try post()
    post.setupHelioData(contentWidth: 400, theme: theme, fetchAvatar: false)
    let wide = try #require(post.pageLayout(on: .fixture(900), theme: theme))
    let narrow = try #require(post.pageLayout(on: .fixture(600), theme: theme))
    #expect((narrow.mediaSize?.width ?? 0) < (wide.mediaSize?.width ?? 0))
  }

  @Test func feedManagerPassesCurrentContentWidthAndRelayoutsIfWidthChangesInFlight() async throws {
    let credential = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant")
    var capturedWidths: [Double] = []
    let fetchedPost = try post()
    var managerRef: FeedItemsManager?
    let manager = FeedItemsManager(sorting: .best, surface: .fixture(400), currentCredential: { credential }, fetchFn: { _, _, _, _, context in
      capturedWidths.append(context.surface.width)
      fetchedPost.setupHelioData(surface: context.surface, theme: self.theme, fetchAvatar: false)
      managerRef?.surface = .fixture(700)
      return .page([.post(fetchedPost)], "after-1")
    })
    managerRef = manager

    await manager.reload()
    #expect(capturedWidths == [400])
    #expect(fetchedPost.helioData?.surface?.width == 700)

    await manager.loadMore()
    #expect(capturedWidths == [400, 700])
  }

  @Test func crosspostInitialLayoutUsesColumnWidthWithoutDoubleSubtractingPadding() throws {
    var embeddedJSON = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    embeddedJSON["id"] = "embedded"
    embeddedJSON["url"] = "https://i.redd.it/abc.jpg"
    embeddedJSON["preview"] = ["images": [["source": ["url": "https://preview.redd.it/abc.jpg?s=sig", "width": 1000, "height": 500]]]]
    var outerJSON = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    outerJSON["id"] = "outer"
    outerJSON["crosspost_parent_list"] = [embeddedJSON]
    let crosspostData = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: outerJSON))
    let crosspost = Post(data: crosspostData, contentWidth: 500, theme: theme, fetchAvatar: false)

    #expect(crosspost.helioData?.extractedMedia == nil)
    let embedded = try #require(crosspost.helioData?.crosspostOriginal)
    #expect(embedded.helioData?.surface?.width == 500)
    let initialWidth = embedded.helioData?.postDimensions.mediaSize?.width

    crosspost.relayout(contentWidth: 500, theme: theme)
    #expect(embedded.helioData?.surface?.width == 500)
    #expect(embedded.helioData?.postDimensions.mediaSize?.width == initialWidth)
  }

  @Test func aCrosspostedImageIsMeasuredTheWayItIsDrawn() throws {
    let previous = Defaults[.PostLinkDefSettings]
    defer { Defaults[.PostLinkDefSettings] = previous }
    Defaults[.PostLinkDefSettings].compactMode.enabled = true
    var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    json["id"] = "outer"
    json["crosspost_parent_list"] = try [JSONSerialization.jsonObject(with: JSONEncoder().encode(#require(post().data)))]
    let data = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
    let post = Post(data: data, contentWidth: 500, theme: theme, fetchAvatar: false)
    let inRow = try #require(post.helioData?.crosspostOriginal?.helioData)
    #expect(!inRow.postDimensions.compact)
    #expect(inRow.postDimensions == inRow.postDimensionsForcedNormal)

    post.relayout(contentWidth: 600, theme: theme)
    #expect(!inRow.postDimensions.compact)
    let onPage = try #require(post.pageLayout(on: .fixture(900), theme: theme)?.crosspostOriginal?.helioData)
    #expect(onPage.postDimensions.compact)
  }
}
