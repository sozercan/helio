import SwiftUI

struct LightBoxElementView: View {
  var el: ImgExtracted
  var width: CGFloat
  var label: String?
  var onTap: (() -> Void)?
  var onSwipe: ((Int) -> Void)?
  var onHold: ((LightBoxScrub) -> Void)?
  var doLiveText: Bool
  var showOverlay: Bool
  var liveText: LightBoxLiveText?
  var gifScrubber: GIFScrubber?
  @Binding var isZoomed: Bool
  @State private var measuredSize: MediaSize?
  var body: some View {
    ZoomableScrollView(imageSize: el.size ?? measuredSize, onTap: onTap, onSwipe: onSwipe, onHold: onHold, isZoomed: $isZoomed) {
      URLImage(url: el.url, doLiveText: doLiveText, showOverlay: showOverlay, posterURL: el.posterURL, videoURL: el.videoURL, mediaSize: el.size, previewURLs: el.previewURLs, gifScrubber: gifScrubber, keepsInMemory: false)
        .environment(\.lightBoxLiveText, liveText)
        .scaledToFit()
        .onGeometryChange(for: MediaSize?.self) { el.size == nil ? MediaSize($0.size) : nil } action: { measuredSize = $0 }
    }
    .modifier(LightBoxImageAccessibility(label: label ?? String(localized: "Image"), keepsLiveText: doLiveText))
    .id(el.id)
    .frame(width: width)
    .preferredColorScheme(.dark)
    .edgesIgnoringSafeArea(.all)
    .statusBar(hidden: true)
  }
}

private struct LightBoxImageAccessibility: ViewModifier {
  var label: String
  var keepsLiveText: Bool

  func body(content: Content) -> some View {
    if keepsLiveText {
      content
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    } else {
      content
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isImage)
    }
  }
}
