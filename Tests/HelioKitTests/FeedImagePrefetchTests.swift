import Foundation
import Nuke
import Testing
@testable import HelioKit

@MainActor
struct FeedImagePrefetchTests {
  private func gallery(_ count: Int) throws -> [ImgExtracted] {
    try (0 ..< count).map { index in
      let url = try #require(URL(string: "https://example.com/\(index).jpg"))
      let thumbnail = try #require(URL(string: "https://example.com/thumb-\(index).jpg"))
      return ImgExtracted(url: url, size: .square, request: ImageRequest(url: thumbnail))
    }
  }

  @Test(arguments: [(1, 1), (2, 2), (3, 3), (4, 4), (5, 3), (20, 3)])
  func prefetchesOnlyTheThumbnailsShownByEachRow(count: Int, largeCount: Int) throws {
    let images = try gallery(count)
    let post = Post(id: "gallery", subreddit: nil)
    let data = try #require(post.helioData)
    data.extractedMedia = .imgs(images)
    for compact in [true, false] {
      data.layoutCompact = compact
      let requests = FeedItemsManager.imageRequests(in: [.post(post)])
      #expect(requests.map(\.url) == images.prefix(compact ? 1 : largeCount).map(\.request.url))
      #expect(LightBoxMedia.of(data.extractedMedia).compactMap(\.image) == images)
    }
  }

  @Test func missingPosterDoesNotPullInAHiddenImage() throws {
    var images = try gallery(5)
    images[0].videoURL = URL(string: "https://example.com/video.mp4")
    images[1].videoURL = images[0].videoURL
    images[1].posterURL = URL(string: "https://example.com/poster.jpg")
    let post = Post(id: "gallery", subreddit: nil)
    let data = try #require(post.helioData)
    data.extractedMedia = .imgs(images)
    data.layoutCompact = true
    #expect(FeedItemsManager.imageRequests(in: [.post(post)]).isEmpty)
    data.layoutCompact = false
    #expect(FeedItemsManager.imageRequests(in: [.post(post)]).map(\.url) == [images[1].posterURL, images[2].request.url])
  }

  @Test(arguments: [false, nil] as [Bool?])
  func disappearanceCancelsTheOriginalGalleryAfterLayoutChanges(compact: Bool?) throws {
    let images = try gallery(20)
    let post = Post(id: "gallery", subreddit: nil)
    let data = try #require(post.helioData)
    data.extractedMedia = .imgs(images)
    data.layoutCompact = compact
    let prefetches = FeedImagePrefetches()
    var cancelled: [ImageRequest] = []
    let started = FeedItemsManager.imageRequests(in: [.post(post)])
    var window: FeedImagePrefetches.Window? = prefetches.record(started) { cancelled += $0 }

    data.layoutCompact = true
    #expect(FeedItemsManager.imageRequests(in: [.post(post)]).count == 1)
    _ = try #require(window)
    window = nil
    #expect(Set(cancelled.compactMap(\.url)) == Set(images.prefix(3).compactMap(\.request.url)))
  }

  @Test func overlappingWindowsKeepSharedRequestsButCancelOldSizes() throws {
    let url = try #require(URL(string: "https://example.com/image.jpg"))
    let large = ImageRequest(url: url, processors: [ImageProcessors.Resize(width: 300)])
    let compact = ImageRequest(url: url, processors: [ImageProcessors.Resize(width: 90)])
    let shared = ImageRequest(url: url)
    let prefetches = FeedImagePrefetches()
    var cancelled: [ImageRequest] = []
    var first: FeedImagePrefetches.Window? = prefetches.record([large, shared, shared]) { cancelled += $0 }
    var second: FeedImagePrefetches.Window? = prefetches.record([compact, shared]) { cancelled += $0 }

    #expect(first != nil && second != nil)
    first = nil
    #expect(cancelled.map(ImageCacheKey.init(request:)) == [ImageCacheKey(request: large)])
    cancelled.removeAll()
    second = nil
    #expect(Set(cancelled.map(ImageCacheKey.init(request:))) == Set([compact, shared].map(ImageCacheKey.init(request:))))
  }

  @Test func replacingVisibleRowCancelsObsoleteRequestsEvenWhileSwiftUIRetainsOldState() throws {
    let requests = try gallery(3).map(\.request)
    let prefetches = FeedImagePrefetches()
    var cancelled: [ImageRequest] = []
    let large = prefetches.record(requests) { cancelled += $0 }
    let compact = prefetches.record([requests[0]]) { cancelled += $0 }
    large.cancel()
    large.cancel()
    #expect(cancelled.map(\.url) == requests.dropFirst().map(\.url))
    compact.cancel()
    #expect(cancelled.last?.url == requests[0].url)
    #expect(cancelled.count == 3)
  }
}
