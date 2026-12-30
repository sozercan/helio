import Nuke
import SwiftUI

@Observable
class PostHelioData: Equatable {
  static func == (lhs: PostHelioData, rhs: PostHelioData) -> Bool {
    lhs.permaURL == rhs.permaURL
  }

  var permaURL: URL?
  var extractedMedia: MediaExtractedType?
  var extractedMediaForcedNormal: MediaExtractedType?
  var crosspostOriginal: Post?
  var subreddit: Subreddit
  private let listing: PostLayoutScope?

  var avatarImageRequest: ImageRequest?
  var postDimensions: PostDimensions = .zero
  var surface: PostSurface?
  var layoutCompact: Bool?
  private(set) var rowShowsMedia = false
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
  var read: ReadMark?

  init(subreddit: Subreddit, listing: PostLayoutScope? = nil) {
    self.subreddit = subreddit
    self.listing = listing
  }

  var layoutScope: PostLayoutScope {
    listing ?? .feed(subreddit.feed)
  }

  var layout: PostLayout {
    layout(on: surface)
  }

  func layout(on surface: PostSurface?) -> PostLayout {
    CachedDefaults[.SubredditFeedDefSettings].layout(for: layoutScope, compactByDefault: CachedDefaults[.PostLinkDefSettings].compactMode.enabled, posture: surface?.posture)
  }

  func isCompact(on surface: PostSurface) -> Bool {
    !surface.alwaysLarge && layout(on: surface) == .compact
  }

  func rowAppeared(showingMedia: Bool) {
    if rowShowsMedia != showingMedia {
      rowShowsMedia = showingMedia
    }
  }

  func updateHostedVideo(_ video: HostedVideo) {
    for media in [\PostHelioData.extractedMedia, \.extractedMediaForcedNormal] {
      if case let .hosted(current) = self[keyPath: media], current.cacheKey == video.cacheKey {
        self[keyPath: media] = .hosted(video)
      }
    }
  }
}
