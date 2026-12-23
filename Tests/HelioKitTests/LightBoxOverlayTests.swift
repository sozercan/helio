import SwiftUI
import Testing
import VisionKit
@testable import HelioKit

@MainActor
struct LightBoxOverlayTests {
  @Observable
  final class Page {
    var key = "first"
    var author = "SampleOne"
    var age: Double = 5400
    let now = Date().timeIntervalSince1970
  }

  private struct Viewer: View {
    let page: Page

    var body: some View {
      let badge = BadgeKit(numComments: 0, saved: false, author: Author(page.author), authorFullname: "", userFlair: nil, created: page.now - page.age)
      LightBoxOverlay(postKey: page.key, postTitle: "Photo", badgeKit: badge, avatarImageRequest: nil, opacity: 1, navPlace: .posts(.feed), index: 0, count: 1, loading: .constant(false), done: .constant(false), doneNote: .constant(nil))
        .frame(width: 360, height: 480)
    }
  }

  @Test func bylineUpdatesWhenPagingBetweenPostsWithoutAvatarsOrFlair() async throws {
    let page = Page()
    let renderer = ImageRenderer(content: Viewer(page: page))
    func rendered(after previous: Data? = nil) async throws -> Data {
      var image = try #require(renderer.uiImage?.pngData())
      for _ in 0 ..< 100 {
        if image != previous {
          break
        }
        try await Task.sleep(for: .milliseconds(10))
        image = try #require(renderer.uiImage?.pngData())
      }
      return image
    }

    let first = try await rendered()
    page.key = "second"
    page.author = "SampleTwo"
    let second = try await rendered(after: first)
    page.key = "third"
    page.age = 90000
    let third = try await rendered(after: second)
    #expect(first != second)
    #expect(second != third)
  }

  @Test func liveTextFollowsTheImageEvenWhenPagesShareAURL() throws {
    let url = try #require(URL(string: "https://example.com/photo.jpg"))
    let image = ImgExtracted(url: url, size: MediaSize(width: 400, height: 500), request: .init(url: url))
    let post = LightBoxPost(key: "gallery", title: "Gallery", badgeKit: postSampleData.badgeKit)
    let standalone = LightBoxPost(key: "standalone")
    let media = LightBoxMediaStore(pages: post.pages([image, image]) + standalone.pages([image]))
    let first = try #require(media.liveText(0))
    let second = try #require(media.liveText(1))
    let interaction = ImageAnalysisInteraction()
    first.attach(interaction)
    #expect(first.available)
    #expect(!second.available)
    #expect(media.liveText(2) == nil)

    media.show(1)
    #expect(media.liveText(0) === first)
    media.show(2)
    #expect(media.liveText(0) !== first)
  }

  @Test func standaloneLiveTextControlsFollowTheOverlay() {
    let view = LiveTextImageView()
    view.updateSupplementaryInterface(showOverlay: false, liveText: nil, animated: false)
    #expect(view.analysisInteraction.isSupplementaryInterfaceHidden)
    view.updateSupplementaryInterface(showOverlay: true, liveText: nil, animated: false)
    #expect(!view.analysisInteraction.isSupplementaryInterfaceHidden)
  }

  @Test func sharedLiveTextControlsFollowHighlightsEvenWhenTheOverlayIsHidden() {
    let liveText = LightBoxLiveText()
    let view = LiveTextImageView()
    let interaction = view.analysisInteraction
    liveText.attach(interaction)
    interaction.delegate?.interaction(interaction, highlightSelectedItemsDidChange: true)
    #expect(liveText.highlighted)
    view.updateSupplementaryInterface(showOverlay: false, liveText: liveText, animated: false)
    #expect(!interaction.isSupplementaryInterfaceHidden)
    interaction.delegate?.interaction(interaction, highlightSelectedItemsDidChange: false)
    #expect(!liveText.highlighted)
    view.updateSupplementaryInterface(showOverlay: true, liveText: liveText, animated: false)
    #expect(interaction.isSupplementaryInterfaceHidden)
  }
}
