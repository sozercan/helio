import Nuke
import SwiftUI

@Observable
class PostHelioData: Hashable {
  static func == (lhs: PostHelioData, rhs: PostHelioData) -> Bool {
    lhs.permaURL == rhs.permaURL
  }

  var permaURL: URL?
  var extractedMedia: MediaExtractedType?
  var extractedMediaForcedNormal: MediaExtractedType?
  var crosspostOriginal: Post?
  var subreddit: Subreddit
  private let listing: PostLayoutScope?

  var mediaImageRequest: [ImageRequest] = []
  var avatarImageRequest: ImageRequest?
  var postDimensions: PostDimensions = .zero
  var postDimensionsForcedNormal: PostDimensions = .zero
  var surface: PostSurface?
  var layoutCompact: Bool?
  var layoutDynamicTypeSize: DynamicTypeSize?
  var layoutTitleStyle: PostLinkTheme.TitleStyle?
  var titleAttr: NSAttributedString?
  @ObservationIgnored var pageLayout: PostPageLayout?
  @ObservationIgnored var fetchesLinkMetadata = true
  @ObservationIgnored var deferredMediaShown = false
  struct PendingVisit {
    let accountID: UUID?
    let visitedAt: Date
    let clearGeneration: UInt64
  }

  @ObservationIgnored var pendingVisit: PendingVisit?
  @ObservationIgnored let openThreads = NSHashTable<CommentThread>.weakObjects()
  @ObservationIgnored var account: RedditCredential.AuthorizationID?
  var linkMedia: PreviewModel?
  var videoMedia: SharedVideo?
  var postBodyAttr: NSAttributedString?
  var read: ReadMark?

  init(subreddit: Subreddit, listing: PostLayoutScope? = nil) {
    self.subreddit = subreddit
    self.listing = listing
  }

  var layoutScope: PostLayoutScope {
    listing ?? .feed(subreddit.feed)
  }

  var layout: PostLayout {
    CachedDefaults[.SubredditFeedDefSettings].layout(for: layoutScope, compactByDefault: CachedDefaults[.PostLinkDefSettings].compactMode.enabled)
  }

  func isCompact(on surface: PostSurface) -> Bool {
    !surface.alwaysLarge && layout == .compact
  }

  func updateHostedVideo(_ video: HostedVideo) {
    for media in [\PostHelioData.extractedMedia, \.extractedMediaForcedNormal] {
      if case let .hosted(current) = self[keyPath: media], current.cacheKey == video.cacheKey {
        self[keyPath: media] = .hosted(video)
      }
    }
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(permaURL)
    hasher.combine(subreddit)
    hasher.combine(postDimensions)
    hasher.combine(titleAttr)
    hasher.combine(postBodyAttr)
  }
}
