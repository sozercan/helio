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
    guard helioData.layoutWidth > 0 else { return }
    helioData.postDimensions = getPostDimensions(post: self, helioData: helioData, columnWidth: helioData.layoutWidth, secondary: helioData.layoutSecondary, rawTheme: theme, subId: helioData.subreddit?.settingsKey, dynamicTypeSize: textSize, windowHeight: helioData.layoutWindowHeight > 0 ? helioData.layoutWindowHeight : .screenH)
  }

  func remeasure(theme: HelioTheme) {
    guard let helioData, helioData.layoutWidth > 0 else { return }
    let textSize = helioData.layoutDynamicTypeSize ?? ContentTextScale.dynamicTypeSize
    let windowHeight = helioData.layoutWindowHeight > 0 ? helioData.layoutWindowHeight : .screenH
    helioData.postDimensions = getPostDimensions(post: self, helioData: helioData, columnWidth: helioData.layoutWidth, secondary: helioData.layoutSecondary, rawTheme: theme, compact: helioData.layoutCompact, dynamicTypeSize: textSize, windowHeight: windowHeight)
    helioData.postDimensionsForcedNormal = getPostDimensions(post: self, helioData: helioData, columnWidth: helioData.layoutWidth, secondary: helioData.layoutSecondary, rawTheme: theme, compact: false, dynamicTypeSize: textSize, windowHeight: windowHeight)
  }

  func relayout(contentWidth: Double, theme: HelioTheme, secondary: Bool = false, windowHeight: Double = .screenH) {
    guard let helioData, let data, contentWidth > 0 else { return }
    let textSize = ContentTextScale.dynamicTypeSize
    let sub = helioData.subreddit
    let compact = Post.isCompact(data, sub: sub)
    let compactChanged = helioData.layoutCompact != compact
    let mediaChanged = helioData.layoutWidth != contentWidth || helioData.layoutWindowHeight != windowHeight || helioData.layoutSecondary != secondary || compactChanged
    let titleText = theme.postLinks.theme.titleText
    let titleStyle = theme.postLinks.theme.titleStyle
    let titleChanged = helioData.layoutDynamicTypeSize != textSize || helioData.layoutTitleStyle != titleStyle
    guard mediaChanged || titleChanged else { return }
    if mediaChanged {
      if (compactChanged && helioData.extractedMedia?.dependsOnCompact == true) || helioData.extractedMedia?.dependsOnWidth == true {
        helioData.extractedMedia = mediaExtractor(compact: compact, contentWidth: contentWidth, data, theme: theme, fetchLinkMetadata: helioData.fetchesLinkMetadata)
      } else {
        helioData.extractedMedia = helioData.extractedMedia?.relayoutingParts(contentWidth: contentWidth, theme: theme)
      }
      if helioData.extractedMediaForcedNormal?.dependsOnWidth == true {
        helioData.extractedMediaForcedNormal = mediaExtractor(compact: false, contentWidth: contentWidth, data, theme: theme, fetchLinkMetadata: helioData.fetchesLinkMetadata)
      } else {
        helioData.extractedMediaForcedNormal = helioData.extractedMediaForcedNormal?.relayoutingParts(contentWidth: contentWidth, theme: theme)
      }
    }
    helioData.crosspostOriginal?.relayout(contentWidth: contentWidth, theme: theme, secondary: true, windowHeight: windowHeight)
    if titleChanged {
      helioData.titleAttr = createTitleTagsAttrString(titleTheme: titleText, postData: data, textColor: titleText.color.uiColor(), uncoloredFlair: titleStyle.flair, dynamicTypeSize: textSize)
    }
    helioData.postDimensions = getPostDimensions(post: self, helioData: helioData, columnWidth: contentWidth, secondary: secondary, rawTheme: theme, subId: sub?.settingsKey, dynamicTypeSize: textSize, windowHeight: windowHeight)
    helioData.postDimensionsForcedNormal = getPostDimensions(post: self, helioData: helioData, columnWidth: contentWidth, secondary: secondary, rawTheme: theme, compact: false, dynamicTypeSize: textSize, windowHeight: windowHeight)
    helioData.layoutWidth = contentWidth
    helioData.layoutWindowHeight = windowHeight
    helioData.layoutSecondary = secondary
    helioData.layoutCompact = compact
    helioData.layoutDynamicTypeSize = textSize
    helioData.layoutTitleStyle = titleStyle
  }
}

struct PostPageLayout {
  struct Key: Equatable {
    let width: Double
    let windowHeight: Double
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
  func pageLayout(contentWidth: Double, theme: HelioTheme, windowHeight: Double = .screenH) -> PostPageLayout? {
    guard let helioData, let data, contentWidth > 0 else { return nil }
    let source = helioData.extractedMediaForcedNormal
    let key = PostPageLayout.Key(width: contentWidth, windowHeight: windowHeight, theme: theme, source: source, original: helioData.crosspostOriginal.map(ObjectIdentifier.init))
    if let layout = helioData.pageLayout, layout.key == key {
      return layout
    }
    let media = source?.dependsOnWidth == true ? mediaExtractor(compact: false, contentWidth: contentWidth, data, theme: theme, fetchLinkMetadata: helioData.fetchesLinkMetadata) : source?.relayoutingParts(contentWidth: contentWidth, theme: theme)
    let original = Self.crosspostOriginal(of: data, contentWidth: contentWidth, theme: theme, fetchLinkMetadata: helioData.fetchesLinkMetadata)
    if let original, let previous = helioData.pageLayout, previous.key.original == key.original, let pageOwned = previous.crosspostOriginal, pageOwned.id == original.id {
      original.data = pageOwned.data
    }
    let dimensions = getPostDimensions(post: self, helioData: helioData, columnWidth: contentWidth, rawTheme: theme, compact: false, windowHeight: windowHeight)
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
    let windowHeight = windowMetrics.size.height
    return content
      .onChange(of: dynamicTypeSize) { _, size in
        ContentTextScale.dynamicTypeSize = size
        posts().forEach { $0.relayout(contentWidth: contentWidth, theme: theme, secondary: secondary, windowHeight: windowHeight) }
      }
      .task(id: [contentWidth, windowHeight]) {
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        posts().forEach { $0.relayout(contentWidth: contentWidth, theme: theme, secondary: secondary, windowHeight: windowHeight) }
      }
      .onChange(of: feedDefSettings.compactPerSubreddit) {
        withAnimation { posts().forEach { $0.relayout(contentWidth: contentWidth, theme: theme, secondary: secondary, windowHeight: windowHeight) } }
      }
      .onChange(of: postLinkDefSettings.compactMode.enabled) {
        withAnimation { posts().forEach { $0.relayout(contentWidth: contentWidth, theme: theme, secondary: secondary, windowHeight: windowHeight) } }
      }
      .onChange(of: theme.postLinks.theme.titleStyle) {
        posts().forEach { $0.relayout(contentWidth: contentWidth, theme: theme, secondary: secondary, windowHeight: windowHeight) }
      }
  }
}
