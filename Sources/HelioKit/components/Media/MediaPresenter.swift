import Defaults
import NukeUI
import SwiftUI
import YouTubePlayerKit

struct OnlyURL: View {
  @Environment(\.nav) private var nav
  static let height: Double = 22
  var url: URL
  @Environment(\.navColumn) private var navColumn
  var body: some View {
    HStack(spacing: 4) {
      Image(systemName: "link")
      Text(cleanURL(url: url, showPath: false))
    }
    .padding(.horizontal, 6)
    .padding(.vertical, 2)
    .frame(maxHeight: OnlyURL.height)
    .background(Capsule(style: .continuous).fill(Color.accentColor.opacity(0.3)))
    .fontSize(15, .medium)
    .lineLimit(1)
    .foregroundStyle(.white)
    .highPriorityGesture(TapGesture().onEnded {
      nav.openLink(url, from: navColumn)
    })
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isLink)
  }
}

struct MediaPresenter: View, Equatable {
  static func == (lhs: MediaPresenter, rhs: MediaPresenter) -> Bool {
    lhs.compact == rhs.compact && lhs.contentWidth == rhs.contentWidth && lhs.badgeKit == rhs.badgeKit && lhs.cornerRadius == rhs.cornerRadius && lhs.media == rhs.media && lhs.pageMediaSize == rhs.pageMediaSize && lhs.veil == rhs.veil && lhs.isTappable == rhs.isTappable
  }

  var post: Post
  var helioData: PostHelioData
  var fullPage = false
  var pageMediaSize: CGSize?
  weak var controller: UIViewController?
  let postTitle: String
  let badgeKit: BadgeKit
  let avatarImageRequest: ImageRequest?
  let markAsSeen: (() async -> Void)?
  var cornerRadius: Double
  var showURLInstead = false
  let media: MediaExtractedType
  var veil: Sensitivity?
  var isTappable = true
  let compact: Bool
  let contentWidth: CGFloat
  let maxMediaHeightScreenPercentage: MediaHeightLimit

  var body: some View {
    content
      .allowsHitTesting(isTappable)
      .veiled(showURLInstead ? nil : veil, smallIcon: compact, size: fullPage ? pageMediaSize : helioData.postDimensions.mediaSize)
      .task(id: hostedState) {
        if loadsWhenShown {
          post.loadDeferredMedia()
        }
      }
  }

  private var hostedState: HostedVideo.State? {
    if case let .hosted(video) = media {
      video.state
    } else {
      nil
    }
  }

  private var loadsWhenShown: Bool {
    switch media {
    case .hosted: !showURLInstead
    case .linked: !showURLInstead && !compact
    default: false
    }
  }

  @ViewBuilder
  private var content: some View {
    switch media.shown {
    case let .imgs(imgsExtracted):
      if !showURLInstead {
        ImageMediaPost(postTitle: postTitle, badgeKit: badgeKit, avatarImageRequest: avatarImageRequest, markAsSeen: markAsSeen, cornerRadius: cornerRadius, compact: compact, images: imgsExtracted, contentWidth: contentWidth, maxMediaHeightScreenPercentage: maxMediaHeightScreenPercentage, feedPost: fullPage ? nil : helioData)
      }
    case let .video(sharedVideo):
      if !showURLInstead {
        VideoPlayerPost(controller: controller, cachedVideo: sharedVideo, markAsSeen: markAsSeen, compact: compact, contentWidth: contentWidth, url: sharedVideo.url, maxMediaHeightScreenPercentage: maxMediaHeightScreenPercentage, cornerRadius: cornerRadius, lightboxPost: LightBoxPost(key: "opened", title: postTitle, badgeKit: badgeKit, avatarImageRequest: avatarImageRequest, markAsSeen: markAsSeen), feedPost: fullPage ? nil : helioData)
      }
    case .hosted:
      if !showURLInstead {
        ProgressView()
          .progressViewStyle(.circular)
          .frame(maxWidth: .infinity, minHeight: 100)
          .id("streamable-loading")
          .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
          .listRowSeparator(.hidden)
          .listRowBackground(Color.clear)
      }
    case let .yt(ytMediaExtracted):
      if !showURLInstead {
        YTMediaPostPlayer(compact: compact, player: ytMediaExtracted.player, ytMediaExtracted: ytMediaExtracted, contentWidth: contentWidth)
      }
    case let .link(previewModel):
      if let previewURL = previewModel.previewURL {
        if !showURLInstead {
          PreviewLinkContent(compact: compact, viewModel: previewModel, url: previewURL)
        } else {
          OnlyURL(url: previewURL)
        }
      }
    case let .linked(link):
      if showURLInstead {
        OnlyURL(url: link.url)
      } else if compact {
        PreviewLink(url: link.url, compact: compact, previewModel: .shared(link.url, compact: compact))
      } else {
        RedditMediaPost(entity: link.entity)
      }
    }
  }
}
