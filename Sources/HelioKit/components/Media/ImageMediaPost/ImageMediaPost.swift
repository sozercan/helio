import Defaults
import Nuke
import NukeUI
import SwiftUI

struct ImageMediaPostCompactMoreImagesOverlay: View, Equatable {
  var count: Int
  var body: some View {
    Text("\(count)+")
      .fontSize(12, .semibold)
      .padding(.all, 6)
      .background(Circle().fill(.bar))
      .padding(.all, 4)
      .allowsHitTesting(false)
  }
}

struct ImageMediaPost: View, Equatable {
  static let gallerySpacing: CGFloat = 8

  static func thumbnails(in images: [ImgExtracted], compact: Bool) -> ArraySlice<ImgExtracted> {
    if compact {
      return images.prefix(1)
    }
    return images.count > 4 ? images.prefix(3) : images[...]
  }

  static func == (lhs: ImageMediaPost, rhs: ImageMediaPost) -> Bool {
    lhs.postTitle == rhs.postTitle && lhs.images == rhs.images && lhs.compact == rhs.compact && lhs.contentWidth == rhs.contentWidth && lhs.badgeKit == rhs.badgeKit && lhs.cornerRadius == rhs.cornerRadius && lhs.maxMediaHeightScreenPercentage == rhs.maxMediaHeightScreenPercentage
  }

  let postTitle: String
  let badgeKit: BadgeKit
  let avatarImageRequest: ImageRequest?
  let markAsSeen: (() async -> Void)?
  var cornerRadius: Double
  var compact = false
  var images: [ImgExtracted]
  var contentWidth: CGFloat
  var maxMediaHeightScreenPercentage: MediaHeightLimit
  var feedPost: PostHelioData?
  @Environment(\.feedPostsSource) private var feed
  @Environment(\.lightBoxPresenter) private var presenter
  @Environment(\.screenAccount) private var account
  @Environment(\.lightBoxPostEntity) private var entity
  @Environment(\.discussionState) private var discussionState
  @Environment(\.navPlace) private var navPlace
  @Environment(\.windowMetrics) private var windowMetrics
  @State private var lightbox: LightBoxTimeline?

  private func open(_ index: Int) {
    let own = LightBoxPost(key: "opened", title: postTitle, badgeKit: badgeKit, avatarImageRequest: avatarImageRequest, markAsSeen: markAsSeen, entity: entity).pages(images)
    var timeline = LightBoxTimeline.around(feedPost, in: feed, own: own, start: index)
    timeline.place = navPlace
    timeline.account = account
    timeline.discussionState = discussionState
    if let presenter {
      presenter.timeline = timeline
    } else {
      withAnimation(spring) { lightbox = timeline }
    }
  }

  var body: some View {
    let thumbnails = Self.thumbnails(in: images, compact: compact)
    VStack {
      if thumbnails.count == 1 {
        let img = thumbnails[0]
        let propHeight = (img.size ?? .square).height(fittingWidth: contentWidth)
        let finalHeight = maxMediaHeightScreenPercentage.height(propHeight, windowHeight: windowMetrics.size.height)

        let capped = !compact && img.size != nil && finalHeight < propHeight - 1
        let thumbWidth = compact ? scaledCompactModeThumbSize() : capped ? contentWidth * finalHeight / propHeight : contentWidth
        GalleryThumb(cornerRadius: capped ? 0 : cornerRadius, width: thumbWidth, height: compact ? scaledCompactModeThumbSize() : finalHeight, image: img)
          .equatable()
          .frame(width: capped ? contentWidth : nil)
          .background(capped ? Color.primary.opacity(0.06) : .clear)
          .mask(RR(capped ? cornerRadius : 0, Color.black))
          .onTapGesture { open(0) }
          .mediaImageAccessibility(postTitle, index: 0, count: images.count)
          .overlay(
            !compact || images.count <= 1
              ? nil
              : ImageMediaPostCompactMoreImagesOverlay(count: images.count - 1).equatable(),
            alignment: .bottomTrailing,
          )

      } else if thumbnails.count > 1 {
        let width = ((contentWidth - 8) / 2)
        let height = width
        VStack(spacing: ImageMediaPost.gallerySpacing) {
          HStack(spacing: ImageMediaPost.gallerySpacing) {
            GalleryThumb(cornerRadius: cornerRadius, width: width, height: height, image: thumbnails[0])
              .equatable()
              .onTapGesture { open(0) }
              .mediaImageAccessibility(postTitle, index: 0, count: images.count)

            GalleryThumb(cornerRadius: cornerRadius, width: width, height: height, image: thumbnails[1])
              .equatable()
              .onTapGesture { open(1) }
              .mediaImageAccessibility(postTitle, index: 1, count: images.count)
          }

          if thumbnails.count > 2 {
            HStack(spacing: ImageMediaPost.gallerySpacing) {
              GalleryThumb(cornerRadius: cornerRadius, width: images.count == 3 ? contentWidth : width, height: height, image: thumbnails[2])
                .equatable()
                .onTapGesture { open(2) }
                .mediaImageAccessibility(postTitle, index: 2, count: images.count)
              if thumbnails.count == 4 {
                GalleryThumb(cornerRadius: cornerRadius, width: width, height: height, image: thumbnails[3])
                  .equatable()
                  .onTapGesture { open(3) }
                  .mediaImageAccessibility(postTitle, index: 3, count: images.count)
              } else if images.count > 4 {
                Text("\(images.count - 3)+")
                  .fontSize(24, .medium)
                  .frame(width: width - 56, height: height - 56)
                  .background(Circle().fill(.primary.opacity(0.05)))
                  .frame(width: width, height: height)
                  .onTapGesture { open(0) }
                  .accessibilityLabel("\(images.count - 3) more images")
                  .accessibilityAddTraits(.isButton)
              }
            }
          }
        }
      }
    }
    .frame(maxWidth: compact ? nil : .infinity)
    .fullScreenCover(item: $lightbox) { lightbox in
      LightBoxImage(pages: lightbox.pages, i: lightbox.start, reveal: lightbox.reveal, place: lightbox.place)
    }
  }
}

extension View {
  func mediaImageAccessibility(_ title: String, index: Int, count: Int) -> some View {
    accessibilityElement(children: .ignore)
      .accessibilityLabel(count > 1 ? Text("\(title), image \(index + 1) of \(count)") : Text(verbatim: title))
      .accessibilityAddTraits([.isImage, .isButton])
  }
}

func scaledCompactModeThumbSize(compact: Bool = CachedDefaults[.PostLinkDefSettings].compactMode.enabled, thumbnailSize: ThumbnailSizeModifier = CachedDefaults[.PostLinkDefSettings].compactMode.thumbnailSize) -> CGFloat {
  if compact {
    compactModeThumbSize * thumbnailSize.rawVal
  } else {
    compactModeThumbSize
  }
}
