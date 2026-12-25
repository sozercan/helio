import Defaults
import Nuke
import SwiftUI

struct GalleryThumb: View, Equatable {
  static func == (lhs: GalleryThumb, rhs: GalleryThumb) -> Bool {
    lhs.image == rhs.image && lhs.image.videoURL == rhs.image.videoURL && lhs.width == rhs.width && lhs.height == rhs.height && lhs.cornerRadius == rhs.cornerRadius
  }

  var cornerRadius: Double
  var width: CGFloat
  var height: CGFloat
  var image: ImgExtracted

  var body: some View {
    URLImage(url: image.url, imgRequest: image.request, processors: [.resize(width: width)], size: CGSize(width: width, height: height), posterURL: image.posterURL, videoURL: image.videoURL, previewURLs: image.previewURLs)
      .scaledToFill()
      .zIndex(1)
      .allowsHitTesting(false)
      .frame(width: width, height: height)
      .mask(RR(cornerRadius, Color.black))
      .contentShape(Rectangle())
  }
}
