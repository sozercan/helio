import Foundation
import Nuke
import Testing
@testable import HelioKit

@MainActor
struct PostMediaStripTests {
  private func post(_ changes: [String: Any]) throws -> Post {
    var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    json.merge(changes) { $1 }
    return try Post(data: JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json)), fetchAvatar: false)
  }

  private func image(_ name: String, videoURL: URL? = nil, posterURL: URL? = nil) throws -> ImgExtracted {
    let url = try #require(URL(string: "https://i.redd.it/\(name)"))
    return ImgExtracted(url: url, size: nil, request: ImageRequest(url: url), posterURL: posterURL, videoURL: videoURL)
  }

  @Test func aPhotoReusesTheImageItsRowLoaded() throws {
    let post = try post(["url": "https://i.redd.it/abc.jpg", "preview": ["images": [["source": ["url": "https://preview.redd.it/abc.jpg?s=sig", "width": 1000, "height": 500]]]]])
    let media = post.helioData?.extractedMedia
    guard case let .imgs(images) = media else {
      Issue.record("expected a photo")
      return
    }
    let summary = try #require(PostMediaStrip.Summary(media))
    #expect(summary.kind == .photos(1))
    #expect(summary.thumbnail?.imageId == images[0].request.imageId)
    #expect(summary.thumbnail?.processors.map(\.identifier) == images[0].request.processors.map(\.identifier))
  }

  @Test func aGalleryCountsItsPhotos() throws {
    let summary = try #require(try PostMediaStrip.Summary(.imgs([image("a.jpg"), image("b.jpg"), image("c.jpg")])))
    #expect(summary.kind == .photos(3))
  }

  @Test func aGIFShowsItsPosterAndNeverDownloadsTheAnimation() throws {
    let poster = try #require(URL(string: "https://preview.redd.it/a.png"))
    let withPoster = try #require(try PostMediaStrip.Summary(.imgs([image("a.gif", posterURL: poster)])))
    #expect(withPoster.kind == .gif)
    #expect(withPoster.thumbnail?.url == poster)
    #expect(try PostMediaStrip.Summary(.imgs([image("a.gif")]))?.thumbnail == nil)
  }

  @Test func aVideoShowsItsPoster() throws {
    let url = try #require(URL(string: "https://v.redd.it/a.mp4"))
    let poster = try #require(URL(string: "https://preview.redd.it/a.png"))
    let summary = try #require(PostMediaStrip.Summary(.video(.get(url: url, size: nil, posterURL: poster))))
    #expect(summary.kind == .video)
    #expect(summary.thumbnail?.url == poster)
  }

  @Test func textAndLinkPostsHaveNothingToShrink() throws {
    let link = try post(["url": "https://example.com/article", "domain": "example.com"])
    guard case .link = link.helioData?.extractedMedia else {
      Issue.record("expected a link")
      return
    }
    #expect(PostMediaStrip.Summary(link.helioData?.extractedMedia) == nil)
    #expect(PostMediaStrip.Summary(nil) == nil)
    #expect(PostMediaStrip.Summary(.imgs([])) == nil)
  }

  @Test func onlyARowThatShowsTheMediaMarksThePost() throws {
    let data = try #require(Post(id: "abc").helioData)
    #expect(!data.rowShowsMedia)
    data.rowAppeared(showingMedia: true)
    #expect(data.rowShowsMedia)
    data.rowAppeared(showingMedia: false)
    #expect(!data.rowShowsMedia)
  }
}
