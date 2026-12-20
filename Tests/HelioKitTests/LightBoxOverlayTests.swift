import Testing
import VisionKit
@testable import HelioKit

@MainActor
struct LightBoxOverlayTests {
  @Test func liveTextFollowsTheImageEvenWhenPagesShareAURL() throws {
    let url = try #require(URL(string: "https://example.com/photo.jpg"))
    let image = ImgExtracted(url: url, size: CGSize(width: 400, height: 500), request: .init(url: url))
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

  @Test func leavingLiveTextReturnsToTheSharedBar() {
    let liveText = LightBoxLiveText()
    let interaction = ImageAnalysisInteraction()
    liveText.attach(interaction)
    interaction.delegate?.interaction(interaction, highlightSelectedItemsDidChange: true)
    #expect(liveText.highlighted)
    #expect(!interaction.isSupplementaryInterfaceHidden)
    interaction.delegate?.interaction(interaction, highlightSelectedItemsDidChange: false)
    #expect(!liveText.highlighted)
    #expect(interaction.isSupplementaryInterfaceHidden)
  }
}
