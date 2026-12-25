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

enum MediaHeightLimit: Hashable, Codable {
  case original
  case percent(Double)

  static let sliderRange = 10.0 ... storedOriginal
  private static let storedOriginal = 110.0

  init(stored: Double) {
    self = stored == Self.storedOriginal ? .original : .percent(stored)
  }

  init(from decoder: Decoder) throws {
    try self.init(stored: decoder.singleValueContainer().decode(Double.self))
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(stored)
  }

  var isCap: Bool {
    self != .original
  }

  private var stored: Double {
    switch self {
    case .original: Self.storedOriginal
    case let .percent(value): value
    }
  }

  var isValid: Bool {
    Self.sliderRange.contains(stored)
  }

  var sliderValue: Double {
    get { isValid ? stored : 100 }
    set { self = .init(stored: newValue) }
  }

  func height(_ height: CGFloat, windowHeight: CGFloat) -> CGFloat {
    switch self {
    case .original: height
    case let .percent(value): min(value / 100 * windowHeight, height)
    }
  }
}

struct PostLinkDefSettings: Equatable, Hashable, Codable, Defaults.Serializable {
  var compactMode: CompactPostLinkDefSettings = .init()
  var showAuthor: Bool = true
  var swipeActions = DEFAULT_POST_SWIPE_ACTIONS
  var showVotesCluster: Bool = true
  var showUpVoteRatio: Bool = false
  var blurNSFW: Bool = true
  var isMediaTappable: Bool = true
  var showSelfText: Bool = true
  var enableVotesPopover: Bool = false
  var maxMediaHeightScreenPercentage = MediaHeightLimit.percent(100)
  var readOnScroll: Bool = false
  var lightboxReadsPost: Bool = false
  var dividerPosition: VSide = .bottom
  var titlePosition: VSide = .top
  var hideOnRead: Bool = false
}
