import Defaults
import SwiftUI
import YouTubePlayerKit

extension MediaExtractedType {
  var dependsOnWidth: Bool {
    if case .imgs = self {
      true
    } else {
      false
    }
  }

  var dependsOnCompact: Bool {
    switch self {
    case .imgs, .link: true
    default: false
    }
  }

  func relayoutingParts(contentWidth: Double, theme: HelioTheme) -> MediaExtractedType {
    guard case let .yt(yt) = self else { return self }
    return .yt(YTMediaExtracted(videoID: yt.videoID, size: yt.size, thumbnailURL: yt.thumbnailURL, thumbnailRequest: youTubeThumbnailRequest(yt.thumbnailURL, contentWidth: contentWidth, theme: theme), player: yt.player, author: yt.author, authorURL: yt.authorURL, sourceURL: yt.sourceURL, startSeconds: yt.startSeconds))
  }
}

extension Post {
  func rebuildTitle(theme: HelioTheme) {
    guard let helioData, let data else { return }
    let titleText = theme.postLinks.theme.titleText
    let textSize = helioData.layoutDynamicTypeSize ?? ContentTextScale.dynamicTypeSize
    helioData.titleAttr = createTitleTagsAttrString(titleTheme: titleText, postData: data, textColor: titleText.color.uiColor(), uncoloredFlair: theme.postLinks.theme.titleStyle.flair, dynamicTypeSize: textSize)
    guard let surface = helioData.surface else { return }
    helioData.postDimensions = getPostDimensions(post: self, helioData: helioData, surface: surface, rawTheme: theme, compact: helioData.isCompact(on: surface), dynamicTypeSize: textSize)
  }

  func remeasure(theme: HelioTheme) {
    guard let helioData, let surface = helioData.surface else { return }
    let textSize = helioData.layoutDynamicTypeSize ?? ContentTextScale.dynamicTypeSize
    helioData.postDimensions = getPostDimensions(post: self, helioData: helioData, surface: surface, rawTheme: theme, compact: helioData.layoutCompact ?? false, dynamicTypeSize: textSize)
    helioData.postDimensionsForcedNormal = getPostDimensions(post: self, helioData: helioData, surface: surface, rawTheme: theme, compact: false, dynamicTypeSize: textSize)
  }

  func relayout(on surface: PostSurface, theme: HelioTheme) {
    guard let helioData, let data, surface.width > 0 else { return }
    let contentWidth = surface.width
    let textSize = ContentTextScale.dynamicTypeSize
    let compact = helioData.isCompact(on: surface)
    let compactChanged = helioData.layoutCompact != compact
    let mediaChanged = helioData.surface != surface || compactChanged
    let titleText = theme.postLinks.theme.titleText
    let titleStyle = theme.postLinks.theme.titleStyle
    let titleChanged = helioData.layoutDynamicTypeSize != textSize || helioData.layoutTitleStyle != titleStyle
    guard mediaChanged || titleChanged else { return }
    if mediaChanged {
      if (compactChanged && helioData.extractedMedia?.dependsOnCompact == true) || helioData.extractedMedia?.dependsOnWidth == true {
        helioData.extractedMedia = mediaExtractor(compact: compact, contentWidth: contentWidth, heightLimit: surface.mediaHeightLimit, displayScale: surface.displayScale, data, theme: theme, fetchLinkMetadata: helioData.fetchesLinkMetadata)
      } else {
        helioData.extractedMedia = helioData.extractedMedia?.relayoutingParts(contentWidth: contentWidth, theme: theme)
      }
      if helioData.extractedMediaForcedNormal?.dependsOnWidth == true {
        helioData.extractedMediaForcedNormal = mediaExtractor(compact: false, contentWidth: contentWidth, heightLimit: surface.mediaHeightLimit, displayScale: surface.displayScale, data, theme: theme, fetchLinkMetadata: helioData.fetchesLinkMetadata)
      } else {
        helioData.extractedMediaForcedNormal = helioData.extractedMediaForcedNormal?.relayoutingParts(contentWidth: contentWidth, theme: theme)
      }
    }
    helioData.crosspostOriginal?.relayout(on: surface.crosspostInRow, theme: theme)
    if titleChanged {
      helioData.titleAttr = createTitleTagsAttrString(titleTheme: titleText, postData: data, textColor: titleText.color.uiColor(), uncoloredFlair: titleStyle.flair, dynamicTypeSize: textSize)
    }
    helioData.postDimensions = getPostDimensions(post: self, helioData: helioData, surface: surface, rawTheme: theme, compact: compact, dynamicTypeSize: textSize)
    helioData.postDimensionsForcedNormal = getPostDimensions(post: self, helioData: helioData, surface: surface, rawTheme: theme, compact: false, dynamicTypeSize: textSize)
    helioData.surface = surface
    helioData.layoutCompact = compact
    helioData.layoutDynamicTypeSize = textSize
    helioData.layoutTitleStyle = titleStyle
  }
}

struct PostPageLayout {
  struct Key: Equatable {
    let surface: PostSurface
    let theme: HelioTheme
    let source: MediaExtractedType?
    let original: ObjectIdentifier?
  }

  let key: Key
  let media: MediaExtractedType?
  let crosspostOriginal: Post?
  let mediaSize: CGSize?
}

extension Post {
  func pageLayout(on surface: PostSurface, theme: HelioTheme) -> PostPageLayout? {
    guard let helioData, let data, surface.width > 0 else { return nil }
    let contentWidth = surface.width
    let source = helioData.extractedMediaForcedNormal
    let key = PostPageLayout.Key(surface: surface, theme: theme, source: source, original: helioData.crosspostOriginal.map(ObjectIdentifier.init))
    if let layout = helioData.pageLayout, layout.key == key {
      return layout
    }
    let media = source?.dependsOnWidth == true ? mediaExtractor(compact: false, contentWidth: contentWidth, heightLimit: surface.mediaHeightLimit, displayScale: surface.displayScale, data, theme: theme, fetchLinkMetadata: helioData.fetchesLinkMetadata) : source?.relayoutingParts(contentWidth: contentWidth, theme: theme)
    let original = Self.crosspostOriginal(of: data, account: helioData.account, surface: surface.crosspostOnPage, theme: theme, fetchLinkMetadata: helioData.fetchesLinkMetadata)
    if let original, let previous = helioData.pageLayout, previous.key.original == key.original, let pageOwned = previous.crosspostOriginal, pageOwned.id == original.id {
      original.data = pageOwned.data
    }
    let dimensions = getPostDimensions(post: self, helioData: helioData, surface: surface, rawTheme: theme, compact: false)
    let layout = PostPageLayout(key: key, media: media, crosspostOriginal: original, mediaSize: dimensions.mediaSize)
    helioData.pageLayout = layout
    return layout
  }
}

@MainActor
final class PageYouTubePlayer {
  private struct OwnedPlayer {
    let videoID: String
    let startSeconds: Int?
    let player: YouTubePlayer
  }

  private var current: OwnedPlayer?

  func owning(_ media: MediaExtractedType) -> MediaExtractedType {
    guard case let .yt(yt) = media else { return media }
    if current?.videoID != yt.videoID || current?.startSeconds != yt.startSeconds {
      current = OwnedPlayer(videoID: yt.videoID, startSeconds: yt.startSeconds, player: YouTubePlayer(source: .video(id: yt.videoID), configuration: .init(startTime: yt.startSeconds)))
    }
    guard let player = current?.player else { return media }
    return .yt(YTMediaExtracted(videoID: yt.videoID, size: yt.size, thumbnailURL: yt.thumbnailURL, thumbnailRequest: yt.thumbnailRequest, player: player, author: yt.author, authorURL: yt.authorURL, sourceURL: yt.sourceURL, startSeconds: yt.startSeconds))
  }
}

extension View {
  func relayoutPosts(_ posts: @escaping () -> [Post], contentWidth: Double, theme: HelioTheme, secondary: Bool = false) -> some View {
    modifier(RelayoutPostsModifier(posts: posts, contentWidth: contentWidth, theme: theme, secondary: secondary))
  }
}

private struct RelayoutPostsModifier: ViewModifier {
  let posts: () -> [Post]
  let contentWidth: Double
  let theme: HelioTheme
  let secondary: Bool

  @Default(.SubredditFeedDefSettings) private var feedDefSettings
  @Default(.PostLinkDefSettings) private var postLinkDefSettings
  @Environment(\.contentTypeSize) private var dynamicTypeSize
  @Environment(\.windowMetrics) private var windowMetrics

  func body(content: Content) -> some View {
    let surface = PostSurface(width: contentWidth, windowHeight: windowMetrics.size.height, displayScale: windowMetrics.displayScale, capsMediaHeight: postLinkDefSettings.maxMediaHeightScreenPercentage.isCap, secondary: secondary)
    return content
      .onChange(of: dynamicTypeSize) { _, size in
        ContentTextScale.dynamicTypeSize = size
        posts().forEach { $0.relayout(on: surface, theme: theme) }
      }
      .task(id: surface) {
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        posts().forEach { $0.relayout(on: surface, theme: theme) }
      }
      .onChange(of: feedDefSettings.layouts) {
        withAnimation { posts().forEach { $0.relayout(on: surface, theme: theme) } }
      }
      .onChange(of: postLinkDefSettings.compactMode.enabled) {
        withAnimation { posts().forEach { $0.relayout(on: surface, theme: theme) } }
      }
      .onChange(of: theme.postLinks.theme.titleStyle) {
        posts().forEach { $0.relayout(on: surface, theme: theme) }
      }
  }
}
