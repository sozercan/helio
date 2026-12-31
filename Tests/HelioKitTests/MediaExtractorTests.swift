import Foundation
import HelioCore
import Nuke
import Testing
import UIKit
@testable import HelioKit

struct MediaExtractorTests {
  private func postData(_ overrides: [String: Any]) throws -> PostData {
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as! [String: Any]
    json["url"] = "https://example.com/article"
    json["domain"] = "example.com"
    json.merge(overrides) { $1 }
    return try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
  }

  private func extract(_ overrides: [String: Any]) throws -> MediaExtractedType? {
    try mediaExtractor(compact: false, contentWidth: 400, displayScale: 3, postData(overrides))
  }

  @Test func aCrosspostHasNoMediaOfItsOwnEvenWithVideoMedia() throws {
    let original = try JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData))
    let result = try extract([
      "url": "https://v.redd.it/abc123",
      "preview": ["reddit_video_preview": ["hls_url": "https://v.redd.it/abc123/HLSPlaylist.m3u8", "width": 640, "height": 360]],
      "crosspost_parent_list": [original],
    ])
    #expect(result == nil)
  }

  @Test(arguments: ["https://example.com/clip.mp4", "https://example.com/clip.MP4", "https://example.com/clip.mp4?x=1"])
  func aLinkToAVideoFilePlays(link: String) throws {
    guard case let .video(video)? = try extract(["url": link, "preview": NSNull(), "media": NSNull()]) else {
      Issue.record("expected a video")
      return
    }
    #expect(video.url.absoluteString == link)
  }

  @Test func sizesASingleImageToItsWidthAndOneOfUnknownSizeToFillItsSquare() throws {
    func resize(_ preview: Any?) throws -> String? {
      var overrides: [String: Any] = ["url": "https://i.redd.it/abc.jpg", "domain": "i.redd.it"]
      overrides["preview"] = preview ?? NSNull()
      guard case let .imgs(images)? = try extract(overrides) else { return nil }
      return images.first?.request.processors.first?.identifier
    }
    let known = ["images": [["source": ["url": "https://preview.redd.it/abc.jpg", "width": 1200, "height": 400]]]]
    #expect(try resize(known) == ImageProcessors.Resize(width: 400, unit: .points, upscale: true).identifier)
    let square = ImageProcessors.Resize(size: CGSize(width: 400, height: 400), unit: .points, contentMode: .aspectFill, crop: false, upscale: true)
    #expect(try resize(nil) == square.identifier)
  }

  @Test(arguments: [(4000, 1000), (1200, 1200), (900, 2700)])
  func decodesASingleImageSharpAtTheWidthItsShown(width: Int, height: Int) throws {
    WindowMetrics.current.update(displayScale: UIGraphicsImageRendererFormat.preferred().scale)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let jpeg = try #require(UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
      UIColor.systemTeal.setFill()
      context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
    }.jpegData(compressionQuality: 0.8))
    let preview = ["images": [["source": ["url": "https://preview.redd.it/abc.jpg", "width": width, "height": height]]]]
    guard case let .imgs(images)? = try extract(["url": "https://i.redd.it/abc.jpg", "domain": "i.redd.it", "preview": preview]),
          let request = images.first?.request
    else { Issue.record("expected an image")
      return
    }
    let thumbnail = try #require(request.userInfo[.thumbnailKey] as? ImageRequest.ThumbnailOptions)
    var image = try #require(thumbnail.makeThumbnail(with: jpeg))
    for processor in request.processors {
      image = try #require(processor.process(image))
    }
    let scale = CGFloat.screenScale
    #expect(image.scale == scale, "scale \(image.scale), screen \(scale), \(image.size) points")
    #expect(abs(image.size.width - 400) <= 1)
    #expect(try abs(CGFloat(#require(image.cgImage).width) - 400 * scale) <= scale)
    #expect(abs(image.size.height - 400 * CGFloat(height) / CGFloat(width)) <= 1)
  }

  @Test func playsTheFallbackMP4WhenHLSIsMissing() throws {
    let result = try extract([
      "media": ["reddit_video": ["fallback_url": "https://v.redd.it/abc/DASH_720.mp4", "width": 1280, "height": 720]],
    ])
    guard case let .video(video) = result else { Issue.record("expected video, got \(String(describing: result))")
      return
    }
    #expect(video.url.absoluteString == "https://v.redd.it/abc/DASH_720.mp4")
    #expect(video.size == MediaSize(width: 1280, height: 720))
  }

  @Test func usesThePreviewSizeWhenVideoSizeIsMissing() throws {
    let result = try extract([
      "preview": [
        "reddit_video_preview": ["hls_url": "https://v.redd.it/abc/HLSPlaylist.m3u8"],
        "images": [["source": ["url": "https://preview.redd.it/abc.jpg?s=sig", "width": 300, "height": 200]]],
      ],
    ])
    guard case let .video(video) = result else { Issue.record("expected video, got \(String(describing: result))")
      return
    }
    #expect(video.size == MediaSize(width: 300, height: 200))
  }

  @Test func acceptsYouTubeEmbedsWithOnlyAVideoID() throws {
    let result = try extract([
      "media": ["type": "youtube.com", "oembed": ["html": "<iframe src=\"https://www.youtube.com/embed/dQw4w9WgXcQ?feature=oembed\"></iframe>"]],
    ])
    guard case let .yt(yt) = result else { Issue.record("expected youtube, got \(String(describing: result))")
      return
    }
    #expect(yt.videoID == "dQw4w9WgXcQ")
    #expect(yt.thumbnailURL.absoluteString == "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg")
  }

  @Test func readsTheYouTubeIDFromAnEmbedURLWithoutAQuery() throws {
    let result = try extract([
      "media": ["type": "youtube.com", "oembed": ["html": "<iframe width=\"356\" src=\"https://www.youtube.com/embed/dQw4w9WgXcQ\" frameborder=\"0\"></iframe>"]],
    ])
    guard case let .yt(yt) = result else { Issue.record("expected youtube, got \(String(describing: result))")
      return
    }
    #expect(yt.videoID == "dQw4w9WgXcQ")
  }

  @Test(arguments: [["width": 640], ["height": 360], ["width": 640, "height": 0], [:]])
  func sizesAYouTubePlayerOfUnknownShapeAsWidescreen(dimensions: [String: Int]) throws {
    let embed: [String: Any] = ["html": "<iframe src=\"https://www.youtube.com/embed/dQw4w9WgXcQ\"></iframe>"]
    let result = try extract(["media": ["type": "youtube.com", "oembed": embed.merging(dimensions) { $1 }]])
    guard case let .yt(yt) = result else { Issue.record("expected youtube, got \(String(describing: result))")
      return
    }
    #expect(yt.size.height(fittingWidth: 320) == 180)
  }

  @Test func keepsTheSignatureOnPreviewImageURLs() throws {
    let result = try extract(["url": "https://preview.redd.it/abc.jpg?width=640&s=signature"])
    guard case let .imgs(imgs) = result else { Issue.record("expected image, got \(String(describing: result))")
      return
    }
    #expect(imgs.first?.url.absoluteString == "https://preview.redd.it/abc.jpg?width=640&s=signature")
  }

  @Test func dropsTrackingQueriesFromOtherImageURLs() throws {
    let result = try extract(["url": "https://i.imgur.com/abc.png?utm_source=reddit"])
    guard case let .imgs(imgs) = result else { Issue.record("expected image, got \(String(describing: result))")
      return
    }
    #expect(imgs.first?.url.absoluteString == "https://i.imgur.com/abc.png")
  }

  @Test func keepsOtherQueriesOnImageURLs() throws {
    let result = try extract(["url": "https://cdn.example.com/photo.png?token=abc&utm_source=reddit"])
    guard case let .imgs(imgs) = result else { Issue.record("expected image, got \(String(describing: result))")
      return
    }
    #expect(imgs.first?.url.absoluteString == "https://cdn.example.com/photo.png?token=abc")
  }

  @Test func fallsThroughWhenNoGalleryItemIsUsable() throws {
    let result = try extract([
      "is_gallery": true,
      "gallery_data": ["items": [["media_id": "missing", "id": 1]]],
      "media_metadata": [:],
      "preview": ["images": [["source": ["url": "https://preview.redd.it/abc.jpg?s=sig", "width": 300, "height": 200]]]],
    ])
    guard case let .imgs(imgs) = result else { Issue.record("expected preview image, got \(String(describing: result))")
      return
    }
    #expect(imgs.first?.url.absoluteString == "https://i.redd.it/abc.jpg")
  }

  @Test func repairsFailedGalleryMetadataUsingThumbnailExtensionAndJpegFallback() throws {
    let result = try extract([
      "is_gallery": true,
      "thumbnail": "https://preview.redd.it/abc123.png?width=140&amp;s=sig",
      "gallery_data": ["items": [
        ["media_id": "abc123", "id": 1],
        ["media_id": "def456", "id": 2],
      ]],
      "media_metadata": [
        "abc123": ["status": "failed"],
        "def456": ["status": "failed"],
      ],
    ])
    guard case let .imgs(imgs) = result else {
      Issue.record("expected repaired gallery images, got \(String(describing: result))")
      return
    }
    #expect(imgs.map(\.url.absoluteString) == [
      "https://i.redd.it/abc123.png",
      "https://i.redd.it/def456.png",
    ])
    #expect(imgs.allSatisfy { $0.size == nil })
  }

  @Test func repairsFailedGalleryMetadataWithoutThumbnailUsingJpeg() throws {
    let result = try extract([
      "is_gallery": true,
      "thumbnail": "default",
      "gallery_data": ["items": [["media_id": "abc123", "id": 1]]],
      "media_metadata": ["abc123": ["status": "failed"]],
    ])
    guard case let .imgs(imgs) = result else {
      Issue.record("expected repaired gallery image, got \(String(describing: result))")
      return
    }
    #expect(imgs.map(\.url.absoluteString) == ["https://i.redd.it/abc123.jpeg"])
  }

  @Test func doesNotRepairFailedGalleryMetadataWithUnsafeMediaID() throws {
    let result = try extract([
      "is_gallery": true,
      "gallery_data": ["items": [["media_id": "../evil", "id": 1]]],
      "media_metadata": ["../evil": ["status": "failed"]],
    ])
    guard case .link = result else {
      Issue.record("expected fallthrough to link for unsafe media_id, got \(String(describing: result))")
      return
    }
  }

  @Test func repairsIncompleteRedditHostedGIFMetadata() throws {
    let result = try extract([
      "is_gallery": true,
      "gallery_data": ["items": [["media_id": "gif123", "id": 1]]],
      "media_metadata": [
        "gif123": [
          "status": "unprocessed",
          "e": "AnimatedImage",
          "s": ["x": 480, "y": 270, "gif": "https://i.redd.it/gif123.gif"],
        ],
      ],
    ])
    guard case let .imgs(imgs) = result else {
      Issue.record("expected repaired gif, got \(String(describing: result))")
      return
    }
    #expect(imgs.map(\.url.absoluteString) == ["https://i.redd.it/gif123.gif"])
    #expect(imgs.first?.size == MediaSize(width: 480, height: 270))
  }

  @Test func detectsRedditHostedGIFSourceWithQueryStringAndPreservesMimeOnFailedItem() throws {
    let gifWithQuery = try extract([
      "is_gallery": true,
      "gallery_data": ["items": [["media_id": "gifq1", "id": 1]]],
      "media_metadata": [
        "gifq1": [
          "status": "unprocessed",
          "s": ["x": 320, "y": 240, "gif": "https://i.redd.it/gifq1.gif?s=signature"],
        ],
      ],
    ])
    guard case let .imgs(gifImgs) = gifWithQuery else {
      Issue.record("expected gif with query string, got \(String(describing: gifWithQuery))")
      return
    }
    #expect(gifImgs.map(\.url.absoluteString) == ["https://i.redd.it/gifq1.gif"])

    let failedWithMime = try extract([
      "is_gallery": true,
      "thumbnail": "default",
      "gallery_data": ["items": [["media_id": "png123", "id": 1]]],
      "media_metadata": [
        "png123": [
          "status": "failed",
          "m": "image/png",
        ],
      ],
    ])
    guard case let .imgs(pngImgs) = failedWithMime else {
      Issue.record("expected failed item to keep mime png, got \(String(describing: failedWithMime))")
      return
    }
    #expect(pngImgs.map(\.url.absoluteString) == ["https://i.redd.it/png123.png"])

    let previewMp4Gif = try extract([
      "is_gallery": true,
      "gallery_data": ["items": [["media_id": "gifmp4", "id": 1]]],
      "media_metadata": [
        "gifmp4": [
          "status": "unprocessed",
          "s": ["x": 400, "y": 300, "mp4": "https://preview.redd.it/gifmp4.gif?width=400&amp;format=mp4&amp;s=sig"],
        ],
      ],
    ])
    guard case let .imgs(mp4Imgs) = previewMp4Gif else {
      Issue.record("expected preview.redd.it format=mp4 to recover as gif, got \(String(describing: previewMp4Gif))")
      return
    }
    #expect(mp4Imgs.map(\.url.absoluteString) == ["https://i.redd.it/gifmp4.gif"])

    let nonFormatMp4 = try extract([
      "is_gallery": true,
      "gallery_data": ["items": [["media_id": "notgif", "id": 1]]],
      "media_metadata": [
        "notgif": [
          "status": "unprocessed",
          "s": ["x": 400, "y": 300, "u": "https://preview.redd.it/notgif.jpg?note=format=mp4&amp;s=sig"],
        ],
      ],
    ])
    guard case .link = nonFormatMp4 else {
      Issue.record("expected unrelated mp4 query param not to match gif, got \(String(describing: nonFormatMp4))")
      return
    }
  }

  @Test func givesVideosAndGIFsThePreviewAsPoster() throws {
    let preview: [String: Any] = ["images": [["source": ["url": "https://preview.redd.it/abc.jpg?width=640&amp;s=sig", "width": 640, "height": 480]]]]

    let video = try extract([
      "media": ["reddit_video": ["hls_url": "https://v.redd.it/abc/HLSPlaylist.m3u8", "width": 640, "height": 480]],
      "preview": preview,
    ])
    guard case let .video(shared) = video else { Issue.record("expected video, got \(String(describing: video))")
      return
    }
    #expect(shared.posterURL?.host == "preview.redd.it")
    #expect(shared.posterURL?.query?.contains("s=sig") == true)

    let gif = try extract(["url": "https://i.redd.it/abc.gif", "preview": preview])
    guard case let .imgs(imgs) = gif else { Issue.record("expected image, got \(String(describing: gif))")
      return
    }
    #expect(imgs.first?.posterURL?.host == "preview.redd.it")

    let still = try extract(["url": "https://i.redd.it/abc.png", "preview": preview])
    guard case let .imgs(stills) = still else { Issue.record("expected image, got \(String(describing: still))")
      return
    }
    #expect(stills.first?.posterURL == nil)
  }

  private func sizes(_ path: String, format: String, width: Int, height: Int, cropped: Bool = false) -> [[String: Any]] {
    [108, 216, 320, 640, 960, 1080].map { option in
      ["url": "https://preview.redd.it/\(path)?width=\(option)&amp;format=\(format)&amp;s=sig", "width": option, "height": cropped ? option * 2 : option * height / width]
    }
  }

  private func fetchedWidth(_ url: URL?) -> Double? {
    url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems?.first { $0.name == "width" }?.value.flatMap(Double.init)
  }

  private func singleImage(_ overrides: [String: Any]) throws -> ImgExtracted {
    let media = try extract(overrides)
    guard case let .imgs(images) = media else { throw URLError(.badURL) }
    return try #require(images.first)
  }

  @Test func picksTheSmallestSizeThatStaysSharp() {
    let options = [1080, 320, 640].map { PreviewImg(url: "https://preview.redd.it/a.jpg?width=\($0)", width: $0, height: $0 / 2, id: nil) }
    let sized = SizedMedia.uncropped(options, of: MediaSize(width: 4000, height: 2000))
    #expect(sized.map(\.width) == [320, 640, 1080])
    #expect(sized.smallest(covering: 640)?.width == 640)
    #expect(sized.smallest(covering: 700)?.width == 640)
    #expect(sized.smallest(covering: 900)?.width == 1080)
    #expect(sized.smallest(covering: 1206)?.width == 1080)
    #expect(sized.smallest(covering: 1400) == nil)
    #expect(sized.smallest(covering: 0) == nil)
    #expect(SizedMedia.width(filling: CGSize(width: 100, height: 100), size: MediaSize(width: 300, height: 100)) == 300)
    #expect(SizedMedia.width(filling: CGSize(width: 100, height: 100), size: MediaSize(width: 100, height: 300)) == 100)
    #expect(SizedMedia.width(filling: CGSize(width: 400, height: 196), size: MediaSize(width: 200, height: 100)) == 400)
    #expect(SizedMedia.width(fitting: MediaSize(width: 3000, height: 4500), contentWidth: 800, height: 600) == 400)
    #expect(SizedMedia.width(fitting: MediaSize(width: 4500, height: 3000), contentWidth: 800, height: 600) == 800)
  }

  @Test func fetchesASizedImageButKeepsTheOriginalForSaving() throws {
    let image = try singleImage([
      "url": "https://i.redd.it/abc.jpg",
      "preview": ["images": [["source": ["url": "https://preview.redd.it/abc.jpg?s=sig", "width": 4000, "height": 3000], "resolutions": sizes("abc.jpg", format: "pjpg", width: 4000, height: 3000)]]],
    ])
    #expect(image.url.absoluteString == "https://i.redd.it/abc.jpg")
    let width = try #require(fetchedWidth(image.request.url))
    #expect(width == 960)
    #expect(image.request.url?.query?.contains("s=sig") == true)
    #expect(image.previewURLs.count == 6)
    #expect(image.videoURL == nil)
  }

  @Test func fetchesASmallerImageWhenTheWindowIsTooShortForIt() throws {
    let data = try postData([
      "url": "https://i.redd.it/abc.jpg",
      "preview": ["images": [["source": ["url": "https://preview.redd.it/abc.jpg?s=sig", "width": 3000, "height": 4500], "resolutions": sizes("abc.jpg", format: "pjpg", width: 3000, height: 4500)]]],
    ])
    guard case let .imgs(tall) = mediaExtractor(compact: false, contentWidth: 800, displayScale: 2, data), case let .imgs(capped) = mediaExtractor(compact: false, contentWidth: 800, heightLimit: 600, displayScale: 2, data) else {
      Issue.record("expected images")
      return
    }
    #expect(tall.first?.request.url == tall.first?.url)
    #expect(fetchedWidth(capped.first?.request.url) == 640)

    let gallery = try postData([
      "is_gallery": true,
      "gallery_data": ["items": [["media_id": "only", "id": 1]]],
      "media_metadata": ["only": ["status": "valid", "e": "Image", "m": "image/jpg", "p": [["x": 640, "y": 960, "u": "https://preview.redd.it/only.jpg?width=640&amp;s=sig"]], "s": ["x": 3000, "y": 4500]]],
    ])
    guard case let .imgs(only) = mediaExtractor(compact: false, contentWidth: 800, heightLimit: 600, displayScale: 2, gallery) else {
      Issue.record("expected images")
      return
    }
    #expect(fetchedWidth(only.first?.request.url) == 640)
  }

  @Test func aNewVideoOrPreviewMakesTheMediaDifferent() throws {
    let url = try #require(URL(string: "https://i.redd.it/abc.gif"))
    let image = ImgExtracted(url: url, size: .square, request: ImageRequest(url: url))
    var withVideo = image
    withVideo.videoURL = URL(string: "https://preview.redd.it/abc.gif?format=mp4&s=sig")
    var withPreviews = image
    withPreviews.previewURLs = [url]
    #expect(image == ImgExtracted(url: url, size: .square, request: ImageRequest(url: url)))
    #expect(image != withVideo)
    #expect(image != withPreviews)
  }

  @Test func fetchesTheOriginalWhenRedditCropsItsSizesOrHasNone() throws {
    let source: [String: Any] = ["url": "https://preview.redd.it/tall.jpg?s=sig", "width": 1000, "height": 9000]
    let cropped = try singleImage([
      "url": "https://i.redd.it/tall.jpg",
      "preview": ["images": [["source": source, "resolutions": sizes("tall.jpg", format: "pjpg", width: 1000, height: 9000, cropped: true)]]],
    ])
    #expect(cropped.request.url == cropped.url)
    #expect(cropped.previewURLs.isEmpty)

    let unsized = try singleImage(["url": "https://i.redd.it/tall.jpg", "preview": ["images": [["source": source]]]])
    #expect(unsized.request.url == unsized.url)
  }

  @Test func findsTheLargestSizeAlreadyDownloaded() async throws {
    let name = "previews-\(UUID().uuidString)"
    let cache = try DataCache(name: name)
    defer { try? FileManager.default.removeItem(at: cache.path) }
    let pipeline = ImagePipeline { $0.dataCache = cache }
    let urls = try [320, 640, 1080].map { try #require(URL(string: "https://preview.redd.it/a.jpg?width=\($0)&s=sig")) }
    #expect(await largestCachedImage(of: urls, in: pipeline) == nil)
    for url in urls.dropLast() {
      pipeline.cache.storeCachedData(Data("image".utf8), for: ImageRequest(url: url))
    }
    #expect(await largestCachedImage(of: urls, in: pipeline) == urls[1])
  }

  @Test func playsAGIFAsRedditsVideoAndKeepsTheGIF() throws {
    let source: [String: Any] = ["url": "https://preview.redd.it/abc.gif?format=png8&amp;s=sig", "width": 1200, "height": 900]
    let mp4: [String: Any] = ["source": ["url": "https://preview.redd.it/abc.gif?format=mp4&amp;s=full", "width": 1200, "height": 900], "resolutions": sizes("abc.gif", format: "mp4", width: 1200, height: 900)]
    let gif = try singleImage([
      "url": "https://i.redd.it/abc.gif",
      "preview": ["images": [["source": source, "resolutions": sizes("abc.gif", format: "png8", width: 1200, height: 900), "variants": ["mp4": mp4]]]],
    ])
    #expect(gif.url.absoluteString == "https://i.redd.it/abc.gif")
    #expect(gif.request.url == gif.url)
    #expect(gif.videoURL?.query?.contains("format=mp4&s=sig") == true)
    #expect(gif.posterURL?.query?.contains("format=png8") == true)
    #expect(gif.prefetchRequest?.url == gif.posterURL)

    let withoutVideo = try singleImage(["url": "https://i.redd.it/abc.gif", "preview": ["images": [["source": source, "variants": [String: Any]()]]]])
    #expect(withoutVideo.videoURL == nil)
    #expect(withoutVideo.prefetchRequest?.url == withoutVideo.url)
  }

  @Test func sizesGalleryImagesAndPlaysGalleryGIFsAsVideo() throws {
    func previews(_ id: String, _ height: Int) -> [[String: Any]] {
      [108, 216, 320, 640, 960, 1080].map { ["x": $0, "y": $0 * height / 2000, "u": "https://preview.redd.it/\(id)?width=\($0)&amp;s=sig"] }
    }
    let media = try extract([
      "is_gallery": true,
      "gallery_data": ["items": [["media_id": "still", "id": 1], ["media_id": "moving", "id": 2]]],
      "media_metadata": [
        "still": ["status": "valid", "e": "Image", "m": "image/jpg", "p": previews("still.jpg", 1000), "s": ["x": 2000, "y": 1000, "u": "https://preview.redd.it/still.jpg?s=sig"]],
        "moving": ["status": "valid", "e": "AnimatedImage", "m": "image/gif", "p": previews("moving.gif", 2000), "s": ["x": 2000, "y": 2000, "gif": "https://i.redd.it/moving.gif", "mp4": "https://preview.redd.it/moving.gif?format=mp4&amp;s=sig"]],
      ],
    ])
    guard case let .imgs(images) = media else { Issue.record("expected images, got \(String(describing: media))")
      return
    }
    #expect(images.map(\.url.absoluteString) == ["https://i.redd.it/still.jpg", "https://i.redd.it/moving.gif"])
    let stillWidth = try #require(fetchedWidth(images[0].request.url))
    #expect(stillWidth == 960)
    #expect(images[0].videoURL == nil)
    #expect(images[1].videoURL?.absoluteString == "https://preview.redd.it/moving.gif?format=mp4&s=sig")
    #expect(images[1].request.url == images[1].url)
  }

  @Test func sizesTheThirdOfThreeGalleryImagesForTheFullWidth() throws {
    let ids = ["a", "b", "c"]
    let sizes: [[String: Any]] = [108, 216, 320, 640, 960, 1080].map { ["x": $0, "y": $0, "u": "https://preview.redd.it/a.jpg?width=\($0)&amp;s=sig"] }
    let media = try extract([
      "is_gallery": true,
      "gallery_data": ["items": ids.enumerated().map { ["media_id": $1, "id": $0] }],
      "media_metadata": Dictionary(uniqueKeysWithValues: ids.map { ($0, ["status": "valid", "e": "Image", "m": "image/jpg", "p": sizes, "s": ["x": 3000, "y": 3000]] as [String: Any]) }),
    ])
    guard case let .imgs(images) = media else { Issue.record("expected images, got \(String(describing: media))")
      return
    }
    #expect(images.map { fetchedWidth($0.request.url) } == [640, 640, 960])
  }

  @Test func coversAGalleryCellNotASquareAroundIt() throws {
    func fetched(_ count: Int, _ index: Int) throws -> Double? {
      let ids = (0 ..< count).map { "m\($0)" }
      let sizes: [[String: Any]] = [108, 216, 320, 640, 960, 1080].map { ["x": $0, "y": $0 / 2, "u": "https://preview.redd.it/a.jpg?width=\($0)&amp;s=sig"] }
      let media = try extract([
        "is_gallery": true,
        "gallery_data": ["items": ids.enumerated().map { ["media_id": $1, "id": $0] }],
        "media_metadata": Dictionary(uniqueKeysWithValues: ids.map { ($0, ["status": "valid", "e": "Image", "m": "image/jpg", "p": sizes, "s": ["x": 3000, "y": 1500]] as [String: Any]) }),
      ])
      guard case let .imgs(images) = media else { return nil }
      return fetchedWidth(images[index].request.url)
    }
    #expect(try fetched(3, 2) == 960)
    #expect(try fetched(1, 0) == 960)
  }

  @Test func sizesAGalleryByTheImagesItCanShow() throws {
    let sizes: [[String: Any]] = [320, 640, 960, 1080].map { ["x": $0, "y": $0, "u": "https://preview.redd.it/a.jpg?width=\($0)&amp;s=sig"] }
    let media = try extract([
      "is_gallery": true,
      "gallery_data": ["items": [["media_id": "missing", "id": 1], ["media_id": "shown", "id": 2]]],
      "media_metadata": ["shown": ["status": "valid", "e": "Image", "m": "image/jpg", "p": sizes, "s": ["x": 3000, "y": 3000]]],
    ])
    guard case let .imgs(images) = media else { Issue.record("expected images, got \(String(describing: media))")
      return
    }
    #expect(images.map { fetchedWidth($0.request.url) } == [960])
  }

  @Test func sizesFeedImagesForTheWholeRowWhenTheyRunEdgeToEdge() throws {
    var theme = defaultTheme
    theme.postLinks.theme.outerHPadding = 0
    theme.postLinks.theme.innerPadding.horizontal = 16
    let data = try postData([
      "url": "https://i.redd.it/abc.jpg",
      "preview": ["images": [["source": ["url": "https://preview.redd.it/abc.jpg?s=sig", "width": 4000, "height": 3000], "resolutions": sizes("abc.jpg", format: "pjpg", width: 4000, height: 3000)]]],
    ])
    func fetched() -> Double? {
      guard case let .imgs(images) = mediaExtractor(compact: false, contentWidth: 416, displayScale: 2, data, theme: theme) else { return nil }
      return fetchedWidth(images.first?.request.url)
    }
    #expect(fetched() == 960)
    theme.postLinks.theme.outerHPadding = 8
    #expect(fetched() == 640)
  }

  @Test func recognizesGIFsByPathExtension() throws {
    #expect(try #require(URL(string: "https://i.redd.it/abc.gif")?.isGIF))
    #expect(try #require(URL(string: "https://i.redd.it/abc.GIF")?.isGIF))
    #expect(try #require(URL(string: "https://i.redd.it/abc.gif?s=signature")?.isGIF))
    #expect(try !#require(URL(string: "https://i.redd.it/abc.png?x=.gif")?.isGIF))
  }

  @Test func aLinkCardOpensFromTheFeedWhateverTheMediaSetting() throws {
    let link = try #require(try extract([:]))
    let video = try #require(try extract(["media": ["reddit_video": ["fallback_url": "https://v.redd.it/abc/DASH_720.mp4", "width": 1280, "height": 720]]]))
    guard case .link = link else {
      Issue.record("expected a link, got \(link)")
      return
    }
    for compact in [false, true] {
      #expect(link.isTappableInFeed(mediaTappable: false, compact: compact))
      #expect(!video.isTappableInFeed(mediaTappable: false, compact: compact))
      #expect(video.isTappableInFeed(mediaTappable: true, compact: compact))
    }
  }
}

struct DeferredLinkPreviewTests {
  private func postData(_ overrides: [String: Any]) throws -> PostData {
    var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    json["is_self"] = false
    json.merge(overrides) { $1 }
    return try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
  }

  @Test func aLinkedSiteIsNotContactedUntilThePreviewShows() throws {
    let data = try postData(["url": "https://example.com/deferred-\(UUID().uuidString)", "domain": "example.com"])
    let post = Post(data: data, contentWidth: 400, theme: defaultTheme, fetchAvatar: false, fetchLinkMetadata: true)
    guard case let .link(model) = post.helioData?.extractedMedia else {
      Issue.record("expected a link")
      return
    }
    #expect(!model.hasStartedLoading)
    model.loadIfNeeded()
    #expect(model.hasStartedLoading)
  }

  @Test func aCrosspostedSiteIsNotContactedUntilThePreviewShows() throws {
    var original = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    original["is_self"] = false
    original["url"] = "https://example.com/original-\(UUID().uuidString)"
    original["domain"] = "example.com"
    let data = try postData(["url": "https://example.com/outer", "crosspost_parent_list": [original]])
    let post = Post(data: data, contentWidth: 400, theme: defaultTheme, fetchAvatar: false, fetchLinkMetadata: true)
    guard case let .link(model) = post.helioData?.crosspostOriginal?.helioData?.extractedMedia else {
      Issue.record("expected a crosspost of a link")
      return
    }
    #expect(!model.hasStartedLoading)
  }

  private func hostedVideo(_ post: Post) -> HostedVideo? {
    guard case let .hosted(video) = post.helioData?.extractedMedia else { return nil }
    return video
  }

  private func streamablePost() throws -> Post {
    let data = try postData(["url": "https://streamable.com/deferred\(UUID().uuidString.prefix(8))", "domain": "streamable.com"])
    return Post(data: data, contentWidth: 400, theme: defaultTheme, fetchAvatar: false, fetchLinkMetadata: true)
  }

  @MainActor
  @Test func aDeferredHostedVideoResolvesOnce() async throws {
    let post = try streamablePost()
    let video = try #require(hostedVideo(post))
    #expect(video.state == .unresolved)
    let shared = try SharedVideo(url: #require(URL(string: "https://example.com/placeholder.mp4")), size: MediaSize(width: 160, height: 90))
    let task = post.resolveHostedVideo(video) { _ in .video(shared) }
    #expect(hostedVideo(post)?.state == .resolving)
    #expect(hostedVideo(post)?.shouldResolve() == false)
    post.setupHelioData(theme: defaultTheme, fetchAvatar: false, fetchLinkMetadata: true)
    #expect(hostedVideo(post)?.state == .resolving)
    await task.value
    #expect(hostedVideo(post)?.state == .ready(shared))
    #expect(hostedVideo(post)?.shouldResolve() == false)
    #expect(post.helioData?.extractedMedia?.shown == .video(shared))
    let sameVideo = HostedVideo(.streamable, shortCode: video.shortCode, pageURL: video.pageURL)
    #expect(sameVideo.state == .ready(shared))

    post.relayout(contentWidth: 900, theme: defaultTheme)
    #expect(hostedVideo(post)?.state == .ready(shared))
  }

  @MainActor
  @Test func aNetworkFailureIsRetriedLaterButAMissingVideoIsNot() async throws {
    let post = try streamablePost()
    let video = try #require(hostedVideo(post))
    await post.resolveHostedVideo(video) { _ in .failed(.transport) }.value
    let failed = try #require(hostedVideo(post))
    guard case let .failed(.transport, failedAt) = failed.state, case .link = post.helioData?.extractedMedia?.shown else {
      Issue.record("expected the page's link while the video can't load")
      return
    }
    #expect(!failed.shouldResolve(at: failedAt))
    #expect(failed.shouldResolve(at: failedAt.addingTimeInterval(HostedVideo.retryInterval + 1)))

    post.relayout(contentWidth: 900, theme: defaultTheme)
    #expect(hostedVideo(post) == failed)

    await post.resolveHostedVideo(video) { _ in .failed(.notFound) }.value
    #expect(hostedVideo(post)?.shouldResolve(at: .distantFuture) == false)
  }

  @Test(arguments: [
    "https://www.reddit.com/u/placeholder_user",
    "https://www.reddit.com/r/apple/comments/abc123/a_title/",
    "https://www.reddit.com/r/apple/comments/abc123/a_title/def456/",
    "https://www.reddit.com/r/apple/",
  ])
  func aLinkedRedditEntityLoadsOnlyWhenItShows(url: String) throws {
    let data = try postData(["url": url, "domain": "reddit.com"])
    let eager = Post(data: data, contentWidth: 400, theme: defaultTheme, fetchAvatar: false, fetchLinkMetadata: true)
    #expect(eager.helioData?.fetchesLinkMetadata == true)

    let post = Post(data: data, contentWidth: 400, theme: defaultTheme, fetchAvatar: false, fetchLinkMetadata: false)
    let helioData = try #require(post.helioData)
    guard case let .linked(link) = helioData.extractedMediaForcedNormal else {
      Issue.record("expected a linked Reddit entity")
      return
    }
    #expect(parseRedditURL(link.url.absoluteString) == parseRedditURL(url))
    #expect(!helioData.fetchesLinkMetadata)
    post.loadDeferredMedia()
    #expect(helioData.deferredMediaShown)

    post.setupHelioData(theme: defaultTheme, fetchAvatar: false)
    #expect(helioData.fetchesLinkMetadata)
  }

  @Test(arguments: [
    "https://www.reddit.com/r/apple/comments/",
    "https://www.reddit.com/r/apple/comments",
    "https://www.reddit.com/r/apple/s/placeholder",
    "https://www.reddit.com/r/apple/wiki/index",
    "/r/apple/comments/",
    "/r/apple/s/placeholder",
    "https://notreddit.com/r/apple/",
  ])
  func aRedditURLWithoutAPostOrCommunityStaysALink(url: String) throws {
    let data = try postData(["url": url, "domain": "reddit.com"])
    guard case .link = mediaExtractor(compact: false, contentWidth: 400, data, fetchLinkMetadata: false) else {
      Issue.record("expected a plain link")
      return
    }
  }
}

struct FeedLinkTapTests {
  private func linked(_ target: RedditURLType) throws -> MediaExtractedType {
    try .linked(#require(RedditLink(target)))
  }

  @Test func linkedRedditCardsOpenFromTheFeedWhilePicturesFollowTheSetting() throws {
    for compact in [false, true] {
      #expect(try linked(.post(id: "abc123", subreddit: "apple")).isTappableInFeed(mediaTappable: false, compact: compact))
      #expect(try linked(.subreddit(name: "apple")).isTappableInFeed(mediaTappable: false, compact: compact))
      #expect(try linked(.user(username: "placeholder_user")).isTappableInFeed(mediaTappable: false, compact: compact))
      #expect(!MediaExtractedType.imgs([]).isTappableInFeed(mediaTappable: false, compact: compact))
    }
    let comment = try linked(.comment(id: "def456", postID: "abc123", subreddit: "apple"))
    #expect(!comment.isTappableInFeed(mediaTappable: false, compact: false))
    #expect(comment.isTappableInFeed(mediaTappable: false, compact: true))
  }
}
