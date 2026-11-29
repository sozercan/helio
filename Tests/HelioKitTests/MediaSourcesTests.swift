import Foundation
import Testing
@testable import HelioKit

struct MediaSourcesTests {
  @Test func rendersGiphyCommentsAsImages() {
    let formatted = MarkdownUtil.formatForMarkdown("lol ![gif](giphy|26BRv0ThflsHCqDrG|downsized)")
    #expect(formatted.contains("![gif](https://i.giphy.com/media/26BRv0ThflsHCqDrG/giphy.gif)"))
    #expect(!formatted.contains("helioapp://i.giphy.com"))
  }

  @Test func inlinesBareGifLinks() {
    let formatted = MarkdownUtil.formatForMarkdown("look https://i.imgur.com/abc.gif")
    #expect(formatted.contains("[![https://i.imgur.com/abc.gif](https://i.imgur.com/abc.gif)](helioapp://i.imgur.com/abc.gif)"))
  }

  @Test func stillRoutesOrdinaryLinksThroughHelio() {
    let formatted = MarkdownUtil.formatForMarkdown("[docs](https://example.com/page)")
    #expect(formatted.contains("[docs](helioapp://example.com/page)"))
  }

  @Test func playsImgurGifvAsMP4() {
    #expect(imgurGifvVideoURL("https://i.imgur.com/AbC123.gifv")?.absoluteString == "https://i.imgur.com/AbC123.mp4")
    #expect(imgurGifvVideoURL("http://imgur.com/AbC123.gifv")?.absoluteString == "https://i.imgur.com/AbC123.mp4")
    #expect(imgurGifvVideoURL("https://i.imgur.com/AbC123.jpg") == nil)
    #expect(imgurGifvVideoURL("https://example.com/a.gifv") == nil)
  }

  @Test func readsRedgifsIDs() {
    #expect(StreamableExtracted.redgifsID(from: "https://www.redgifs.com/watch/SomeGifName") == "somegifname")
    #expect(StreamableExtracted.redgifsID(from: "https://v3.redgifs.com/ifr/abcdef") == "abcdef")
    #expect(StreamableExtracted.redgifsID(from: "https://i.redgifs.com/i/abcdef.jpg") == "abcdef")
    #expect(StreamableExtracted.redgifsID(from: "https://redgifs.com/users/someone") == nil)
    #expect(StreamableExtracted.redgifsID(from: "https://notredgifs.com/watch/abc") == nil)
    #expect(StreamableExtracted(redgifsID: "abc").cacheKey == "redgifs:abc")
  }

  @Test func picksTheHDRedgifsVideo() throws {
    let json = #"{"gif":{"urls":{"hd":"https://media.redgifs.com/Abc.mp4","sd":"https://media.redgifs.com/Abc-mobile.mp4"},"width":720,"height":1280}}"#
    let response = try JSONDecoder().decode(RedgifsResolver.GifResponse.self, from: Data(json.utf8))
    let video = try #require(RedgifsResolver.video(from: response))
    #expect(video.url.absoluteString == "https://media.redgifs.com/Abc.mp4")
    #expect(video.size == CGSize(width: 720, height: 1280))
  }

  @Test func expandsEachBareGifLinkOnALineSeparately() {
    let formatted = MarkdownUtil.formatForMarkdown("https://i.imgur.com/a.gif and https://i.imgur.com/b.gif")
    #expect(formatted.contains("](https://i.imgur.com/a.gif)"))
    #expect(formatted.contains("](https://i.imgur.com/b.gif)"))
    #expect(!formatted.contains("a.gif and"))
  }

  @MainActor
  @Test func prefersRedgifsAndGifvOverStillImages() {
    let redgifsImage = PostData.fixture(id: "r", url: "https://i.redgifs.com/i/abcdef.jpg")
    if case let .streamable(extracted) = mediaExtractor(compact: false, redgifsImage) {
      #expect(extracted.provider == .redgifs)
    } else {
      Issue.record("Expected a Redgifs video")
    }
    let gifv = PostData.fixture(id: "g", url: "https://i.imgur.com/AbC123.gifv")
    if case .video = mediaExtractor(compact: false, gifv) {} else {
      Issue.record("Expected a gifv video")
    }
  }

  @MainActor
  @Test func relayoutKeepsAResolvedOrFailedStream() throws {
    let theme = InMemoryTheme.shared.currentTheme
    let fallback = try MediaExtractedType.link(PreviewModel.shared(#require(URL(string: "https://www.redgifs.com/watch/gone")), compact: false, fetch: false))
    let fresh = MediaExtractedType.streamable(StreamableExtracted(redgifsID: "gone"))
    if case .link = Post.keepingResolvedStream(fresh, previous: fallback, contentWidth: 300, theme: theme) {} else {
      Issue.record("Expected the fallback link to stay")
    }
    if case .streamable = Post.keepingResolvedStream(fresh, previous: fresh, contentWidth: 300, theme: theme) {} else {
      Issue.record("Expected a pending stream to stay pending")
    }
  }

  @Test func leavesPagesWithImageNamesInTheQueryAsLinks() {
    let formatted = MarkdownUtil.formatForMarkdown("see https://example.com/view?file=clip.gif now")
    #expect(!formatted.contains("![https://example.com/view?file=clip.gif]"))
    #expect(MarkdownUtil.formatForMarkdown("https://i.imgur.com/a.gif?w=200").contains("](https://i.imgur.com/a.gif?w=200)"))
    #expect(!MarkdownUtil.formatForMarkdown("https://example.com/view#clip.gif").contains("![https://example.com/view#clip.gif]"))
  }
}
