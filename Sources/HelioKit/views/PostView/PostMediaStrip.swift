import Nuke
import SwiftUI

extension EnvironmentValues {
  @Entry var isBesideFeedPane = false
}

struct PostMediaStrip: View {
  struct Summary {
    enum Kind: Equatable {
      case photos(Int), gif, video
    }

    let kind: Kind
    let thumbnail: ImageRequest?

    init?(_ media: MediaExtractedType?) {
      switch media?.shown {
      case let .imgs(images):
        guard let first = images.first else { return nil }
        let isGIF = first.videoURL != nil || first.url.isGIF
        kind = images.count == 1 && isGIF ? .gif : .photos(images.count)
        thumbnail = isGIF ? first.posterURL.map { ImageRequest(url: $0) } : first.request
      case let .video(video):
        kind = .video
        thumbnail = video.posterURL.map { ImageRequest(url: $0) }
      case let .yt(video):
        kind = .video
        thumbnail = video.thumbnailRequest
      case .hosted:
        kind = .video
        thumbnail = nil
      case .link, .linked, nil:
        return nil
      }
    }

    var label: LocalizedStringKey {
      switch kind {
      case .photos(1): "Photo"
      case let .photos(count): "\(count) photos"
      case .gif: "GIF"
      case .video: "Video"
      }
    }

    var systemImage: String {
      switch kind {
      case .photos(1): "photo"
      case .photos: "photo.on.rectangle"
      case .gif, .video: "play.fill"
      }
    }
  }

  private static let thumbnailSize: CGFloat = 44

  let summary: Summary
  let expand: () -> Void

  var body: some View {
    Button(action: expand) {
      HStack(spacing: 12) {
        thumbnail
        Text(summary.label)
          .contentFont(15, .medium)
          .frame(maxWidth: .infinity, alignment: .leading)
        Image(systemName: "chevron.down")
          .fontSize(13, .semibold)
          .foregroundStyle(.secondary)
          .padding(.trailing, 8)
      }
      .padding(6)
      .background(RR(16, Color.primary.opacity(0.1)))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityHint("Shows it full size")
  }

  private var thumbnail: some View {
    LazyImageOpt(request: summary.thumbnail) { state in
      if let image = state.image {
        image
          .resizable()
          .scaledToFill()
          .accessibilityIgnoresInvertColors()
      } else {
        Image(systemName: summary.systemImage)
          .fontSize(17, .medium)
          .foregroundStyle(.secondary)
      }
    }
    .frame(width: Self.thumbnailSize, height: Self.thumbnailSize)
    .background(Color.primary.opacity(0.1))
    .mask(RR(10, Color.black))
    .accessibilityHidden(true)
  }
}
