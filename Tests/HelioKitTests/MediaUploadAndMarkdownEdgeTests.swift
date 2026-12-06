import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import HelioKit

struct MediaUploadAndMarkdownEdgeTests {
  private func makeAnimatedGIF() throws -> Data {
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, 2, nil))
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    for shade: UInt8 in [50, 220] {
      var pixels: [UInt8] = [shade, shade, shade, 255]
      let image: CGImage = try pixels.withUnsafeMutableBytes { rawBuffer in
        let context = try #require(CGContext(
          data: rawBuffer.baseAddress,
          width: 1,
          height: 1,
          bitsPerComponent: 8,
          bytesPerRow: 4,
          space: colorSpace,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
        ))
        return try #require(context.makeImage())
      }
      let frameProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary
      CGImageDestinationAddImage(destination, image, frameProps)
    }
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
  }

  @Test func prepareUploadImagePreservesAnimatedGIF() throws {
    let gif = try makeAnimatedGIF()
    let prepared = try #require(RedditAPI.prepareUploadImage(gif))
    #expect(prepared.filename == "image.gif")
    #expect(prepared.mimeType == "image/gif")
    #expect(prepared.data == gif)
  }

  @Test func rewritesProcessingImgPlaceholderToRedditImage() throws {
    let text = "Look at this: *Processing img abc123xyz...*"
    let formatted = MarkdownUtil.formatForMarkdown(text)
    #expect(formatted.contains("![image](https://i.redd.it/abc123xyz.jpeg)"))

    let pngMetaJSON = #"{"abc123xyz":{"status":"valid","e":"Image","m":"image/png","s":{"y":100,"x":100,"u":"https://preview.redd.it/abc123xyz.png?width=100&amp;auto=webp"}}}"#
    let pngMeta = try JSONDecoder().decode([String: MediaMetadataItem?].self, from: Data(pngMetaJSON.utf8))
    let pngFormatted = MarkdownUtil.formatForMarkdown(text, mediaMetadata: pngMeta)
    #expect(pngFormatted.contains("![image](https://preview.redd.it/abc123xyz.png?width=100&auto=webp)"))

    let gifMetaJSON = #"{"abc123xyz":{"status":"valid","e":"AnimatedImage","m":"image/gif","s":{"y":100,"x":100,"gif":"https://i.redd.it/abc123xyz.gif?a=1&amp;b=2","u":"https://preview.redd.it/abc123xyz.png"}}}"#
    let gifMeta = try JSONDecoder().decode([String: MediaMetadataItem?].self, from: Data(gifMetaJSON.utf8))
    let gifFormatted = MarkdownUtil.formatForMarkdown(text, mediaMetadata: gifMeta)
    #expect(gifFormatted.contains("![image](https://i.redd.it/abc123xyz.gif?a=1&b=2)"))

    let contentPNG = MarkdownUtil.markdownContent(text, mediaMetadata: pngMeta)
    let contentGIF = MarkdownUtil.markdownContent(text, mediaMetadata: gifMeta)
    #expect(contentPNG != contentGIF)

    let indentedCode = "    *Processing img abc123xyz...*"
    #expect(MarkdownUtil.formatForMarkdown(indentedCode) == indentedCode)

    let quotedIndentedCode = ">     *Processing img abc123xyz...*"
    #expect(MarkdownUtil.formatForMarkdown(quotedIndentedCode) == quotedIndentedCode)

    let listOpeningIndentedCode = "-     *Processing img abc123xyz...*"
    #expect(MarkdownUtil.formatForMarkdown(listOpeningIndentedCode) == listOpeningIndentedCode)

    let indentedBulletCode = "    - *Processing img abc123xyz...*"
    #expect(MarkdownUtil.formatForMarkdown(indentedBulletCode) == indentedBulletCode)

    let indentedOrderedCode = "    1. *Processing img abc123xyz...*"
    #expect(MarkdownUtil.formatForMarkdown(indentedOrderedCode) == indentedOrderedCode)

    let indentedBulletThenFollowingCode = "    - item\n\n    *Processing img abc123xyz...*"
    #expect(MarkdownUtil.formatForMarkdown(indentedBulletThenFollowingCode) == indentedBulletThenFollowingCode)

    let listContinuation = "- Item\n\n    *Processing img abc123xyz...*"
    #expect(MarkdownUtil.formatForMarkdown(listContinuation).contains("![image](https://i.redd.it/abc123xyz.jpeg)"))

    let listAfterFence = "- ~~~\n  code\n  ~~~\n\n    *Processing img abc123xyz...*"
    #expect(MarkdownUtil.formatForMarkdown(listAfterFence).contains("![image](https://i.redd.it/abc123xyz.jpeg)"))

    let emptyListWithFence = "- \n  item\n    ~~~\n    r/swift\n    ~~~"
    #expect(MarkdownUtil.formatForMarkdown(emptyListWithFence) == emptyListWithFence)
  }

  @MainActor
  @Test func extractsYouTubeStartTimestampsAndPreservesAcrossRelayoutAndPagePlayer() throws {
    let cases: [(url: String, expectedStart: Int?)] = [
      ("https://youtu.be/dQw4w9WgXcQ?t=90", 90),
      ("https://www.youtube.com/watch?v=dQw4w9WgXcQ&start=45", 45),
      ("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=1h2m3s", 3723),
      ("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=3000000000000000h", nil),
    ]
    for item in cases {
      var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
      json["url"] = item.url
      json["domain"] = "youtube.com"
      json["is_self"] = false
      json["media"] = NSNull()
      let post = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
      let extracted = mediaExtractor(compact: false, contentWidth: 360, post)
      guard case let .yt(yt) = extracted else {
        Issue.record("Expected .yt for \(item.url)")
        continue
      }
      #expect(yt.startSeconds == item.expectedStart)
      #expect(yt.sourceURL?.absoluteString == item.url)
      #expect(yt.player.configuration.startTime == item.expectedStart)

      let relaid = MediaExtractedType.yt(yt).relayoutingParts(contentWidth: 500, theme: defaultTheme)
      guard case let .yt(relaidYT) = relaid else {
        Issue.record("Expected relaid .yt")
        continue
      }
      #expect(relaidYT.startSeconds == item.expectedStart)
      #expect(relaidYT.sourceURL?.absoluteString == item.url)

      let pagePlayer = PageYouTubePlayer()
      let owned = pagePlayer.owning(relaid)
      guard case let .yt(ownedYT) = owned else {
        Issue.record("Expected owned .yt")
        continue
      }
      #expect(ownedYT.startSeconds == item.expectedStart)
      #expect(ownedYT.sourceURL?.absoluteString == item.url)
      #expect(ownedYT.player.configuration.startTime == item.expectedStart)
    }
  }

  @Test(arguments: [
    "https://www.youtube.com/shorts/dQw4w9WgXcQ",
    "https://youtu.be/dQw4w9WgXcQ",
    "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
  ])
  func extractsPlainYouTubeShortsAndYoutuBeWithoutOEmbed(url: String) throws {
    var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    json["url"] = url
    json["domain"] = "youtube.com"
    json["is_self"] = false
    json["media"] = NSNull()
    let post = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
    let extracted = mediaExtractor(compact: false, contentWidth: 360, post)
    guard case let .yt(yt) = extracted else {
      Issue.record("Expected .yt, got \(String(describing: extracted))")
      return
    }
    #expect(yt.videoID == "dQw4w9WgXcQ")

    var spoof = json
    spoof["url"] = "https://notyoutube.com/watch?v=dQw4w9WgXcQ"
    spoof["domain"] = "notyoutube.com"
    let spoofPost = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: spoof))
    if case .yt = mediaExtractor(compact: false, contentWidth: 360, spoofPost, fetchLinkMetadata: false) {
      Issue.record("Spoofed host should not extract as YouTube")
    }
  }
}
