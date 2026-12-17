import Defaults
import Foundation
import SwiftUI

enum ThumbnailSizeModifier: Codable, CaseIterable, Identifiable, Defaults.Serializable {
  var id: CGFloat {
    self.rawVal
  }

  case hidden, small, medium, large

  var rawVal: CGFloat {
    switch self {
    case .hidden: 0.0
    case .small: 0.75
    case .medium: 1.0
    case .large: 1.25
    }
  }
}

enum HSide: String, Equatable, Codable, Hashable, Defaults.Serializable {
  case leading, trailing
}

enum VSide: String, Equatable, Codable, Hashable, Defaults.Serializable {
  case top, bottom
}

struct CompactPostLinkDefSettings: Equatable, Hashable, Codable, Defaults.Serializable {
  var enabled: Bool = false
  var thumbnailSize: ThumbnailSizeModifier = .small
  var thumbnailSide: HSide = .leading
  var voteButtonsSide: HSide = .trailing
  var showPlaceholderThumbnail: Bool = false
}

struct PostLinkDefSettings: Equatable, Hashable, Codable, Defaults.Serializable {
  static let mediaHeightRange = 10.0 ... 110.0
  private static let defaultMediaHeight = 100.0

  var compactMode: CompactPostLinkDefSettings = .init()
  var showAuthor: Bool = true
  var swipeActions = DEFAULT_POST_SWIPE_ACTIONS
  var showVotesCluster: Bool = true
  var showUpVoteRatio: Bool = false
  var blurNSFW: Bool = true
  var isMediaTappable: Bool = true
  var showSelfText: Bool = true
  var enableVotesPopover: Bool = false
  var maxMediaHeightScreenPercentage = Self.defaultMediaHeight
  var readOnScroll: Bool = false
  var lightboxReadsPost: Bool = false
  var dividerPosition: VSide = .bottom
  var titlePosition: VSide = .top
  var hideOnRead: Bool = false

  var mediaHeightForSlider: Double {
    get { Self.mediaHeightRange.contains(maxMediaHeightScreenPercentage) ? maxMediaHeightScreenPercentage : Self.defaultMediaHeight }
    set { maxMediaHeightScreenPercentage = newValue }
  }

  func withBlurNSFW(_ blur: Bool) -> PostLinkDefSettings {
    var copy = self
    copy.blurNSFW = blur
    return copy
  }
}
