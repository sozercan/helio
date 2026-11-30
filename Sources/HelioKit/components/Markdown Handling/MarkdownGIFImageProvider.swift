import MarkdownUI
import Nuke
import SwiftUI

struct HelioMarkdownImageProvider: ImageProvider {
  func makeImage(url: URL?) -> some View {
    if let url, url.pathExtension.lowercased() == "gif" {
      MarkdownGIF(url: url)
    } else {
      DefaultImageProvider().makeImage(url: url)
    }
  }
}

extension ImageProvider where Self == HelioMarkdownImageProvider {
  static var helio: Self {
    .init()
  }
}

private struct MarkdownGIF: View {
  let url: URL
  @State private var loaded: (data: Data, size: CGSize)?

  var body: some View {
    Group {
      if let loaded, loaded.size.width > 0, loaded.size.height > 0 {
        GIFImage(data: loaded.data, size: loaded.size)
          .aspectRatio(loaded.size, contentMode: .fit)
          .frame(maxWidth: min(loaded.size.width, 320))
      } else {
        Color.clear.frame(width: 0, height: 0)
      }
    }
    .task(id: url) {
      guard let (data, _) = try? await ImagePipeline.shared.data(for: ImageRequest(url: url)), let image = UIImage(data: data) else { return }
      loaded = (data, image.size)
    }
  }
}
