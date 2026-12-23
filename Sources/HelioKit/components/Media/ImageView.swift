import NukeUI
import SwiftUI

struct ImageView: View {
  var url: URL
  @Namespace var presentationNamespace

  var body: some View {
    LightBoxImage(i: 0, imagesArr: [ImgExtracted(url: url, size: nil, request: ImageRequest(url: url))])
  }
}
