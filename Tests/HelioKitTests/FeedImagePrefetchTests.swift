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
}
