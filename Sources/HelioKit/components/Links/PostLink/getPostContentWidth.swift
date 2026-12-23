import Defaults
import Foundation
import SwiftUI

func getPostContentWidth(contentWidth: Double = .screenW, secondary: Bool = false, theme: HelioTheme? = nil) -> CGFloat {
  let selectedTheme = theme ?? InMemoryTheme.shared.currentTheme
  let theme = selectedTheme.postLinks.theme
  return contentWidth - (((theme.innerPadding.horizontal * (secondary ? 2 : 1)) + theme.outerHPadding) * 2)
}

func isFullBleedMedia(_ media: MediaExtractedType?, theme: PostLinkTheme, secondary: Bool, compact: Bool) -> Bool {
  guard !compact, !secondary, theme.outerHPadding == 0 else { return false }
  switch media?.shown {
  case .imgs, .video: return true
  default: return false
  }
}

struct PostDimensions: Hashable, Equatable {
  static var zero: PostDimensions {
    PostDimensions(contentWidth: 0, titleSize: .zero, dividerSize: .zero, badgeSize: .zero, spacingHeight: 0)
  }

  let contentWidth: Double
  let titleSize: CGSize
  var bodySize: CGSize?
  var urlTagHeight: Double?
  var mediaSize: CGSize?
  var dividerSize: CGSize?
  var badgeSize: CGSize
  var spacingHeight: Double
  var padding: CGSize {
    self.theme.innerPadding.toSize()
  }

  var theme: PostLinkTheme
  var compact: Bool
  var compactMediaBelowTitle: Bool
  var size: CGSize {
    let tagHeight = urlTagHeight == nil ? 0 : (self.spacingHeight / 2) + (self.urlTagHeight ?? 0)
    let besideHeight = self.titleSize.height + self.spacingHeight + self.badgeSize.height + tagHeight
    let compactHeight = if compactMediaBelowTitle, let mediaSize {
      besideHeight + self.theme.verticalElementsSpacing + mediaSize.height
    } else {
      max(besideHeight, mediaSize?.height ?? 0)
    }
    let normalHeight = self.titleSize.height + (self.bodySize?.height ?? 0) + (self.mediaSize?.height ?? 0) + (self.dividerSize?.height ?? 00) + self.badgeSize.height + self.spacingHeight
    return CGSize(
      width: self.contentWidth + (self.padding.width * 2),
      height: (self.compact ? compactHeight : normalHeight) + (self.padding.height * 2),
    )
  }

  init(contentWidth: Double, compact: Bool? = nil, compactMediaBelowTitle: Bool = false, theme: PostLinkTheme? = nil, titleSize: CGSize, bodySize: CGSize? = nil, urlTagHeight: Double? = nil, mediaSize: CGSize? = nil, dividerSize: CGSize? = nil, badgeSize: CGSize, spacingHeight: Double) {
    self.contentWidth = contentWidth
    self.compactMediaBelowTitle = compactMediaBelowTitle
    self.compact = compact ?? CachedDefaults[.PostLinkDefSettings].compactMode.enabled
    self.theme = theme ?? InMemoryTheme.shared.currentTheme.postLinks.theme
    self.titleSize = titleSize
    self.bodySize = bodySize
    self.urlTagHeight = urlTagHeight
    self.mediaSize = mediaSize
    self.dividerSize = dividerSize
    self.badgeSize = badgeSize
    self.spacingHeight = spacingHeight
  }
}

func getPostDimensions(post: Post, helioData: PostHelioData? = nil, columnWidth: Double = .screenW, secondary: Bool = false, rawTheme: HelioTheme? = nil, compact: Bool? = nil, subId: String? = nil, dynamicTypeSize: DynamicTypeSize = ContentTextScale.dynamicTypeSize, windowHeight: Double = .screenH) -> PostDimensions {
  if let data = post.data {
    let selectedTheme = rawTheme ?? InMemoryTheme.shared.currentTheme
    let showSelfPostThumbnails = CachedDefaults[.PostLinkDefSettings].compactMode.showPlaceholderThumbnail
    let compact = compact ?? CachedDefaults[.SubredditFeedDefSettings].compactPerSubreddit[subId ?? data.subreddit_id ?? ""] ?? CachedDefaults[.PostLinkDefSettings].compactMode.enabled
    let showAuthorOnPostLinks = CachedDefaults[.PostLinkDefSettings].showAuthor
    let extractedMedia = compact ? helioData?.extractedMedia : helioData?.extractedMediaForcedNormal
    let crosspostOriginal = helioData?.crosspostOriginal
    let theresMedia = extractedMedia != nil || crosspostOriginal != nil
    let compactImgSize = scaledCompactModeThumbSize()
    let theme = selectedTheme.postLinks.theme
    let postGeneralSpacing = theme.verticalElementsSpacing + theme.linespacing
    let title = data.title
    let body = data.selftext ?? ""

    var ACC_titleHeight: Double = 0
    var ACC_bodyHeight: Double = 0

    let contentWidth: CGFloat = columnWidth - (((theme.innerPadding.horizontal * (secondary ? 2 : 1)) + theme.outerHPadding) * 2)

    let mediaWidth = contentWidth + (isFullBleedMedia(extractedMedia, theme: theme, secondary: secondary, compact: compact) ? theme.innerPadding.horizontal * 2 : 0)

    var ACC_mediaSize: CGSize = .zero
    let compactMediaSize = CGSize(width: compactImgSize, height: compactImgSize)

    var urlTagHeight: Double? = nil
    if compact {
      ACC_mediaSize = theresMedia || showSelfPostThumbnails ? compactMediaSize : .zero
    } else {
      if let extractedMedia {
        ACC_mediaSize = fullMediaSize(extractedMedia, contentWidth: contentWidth, mediaWidth: mediaWidth, windowHeight: windowHeight)
      } else if let crosspostOriginal {
        ACC_mediaSize = crosspostOriginal.helioData?.postDimensions.size ?? .zero
      }
    }

    switch extractedMedia?.shown {
    case .link, .linked:
      urlTagHeight = OnlyURL.height
    default:
      if crosspostOriginal != nil {
        urlTagHeight = OnlyURL.height
      }
    }

    let compactMediaBelowTitle = compact && dynamicTypeSize.isAccessibilitySize
    let compactTitleWidth = postGeneralSpacing + VotesCluster.verticalWidth + (ACC_mediaSize.width > 0 && !compactMediaBelowTitle ? postGeneralSpacing + ACC_mediaSize.width : 0)

    let titleContentWidth = contentWidth - (compact ? compactTitleWidth : 0)

    func scaledFont(_ size: CGFloat, _ weight: UIFont.Weight, _ role: ContentTextScale.Role) -> UIFont {
      ContentTextScale.font(ofSize: size, weight: weight, relativeTo: role, dynamicTypeSize: dynamicTypeSize)
    }
    let titleFont = scaledFont(theme.titleText.size + 0.35, theme.titleText.weight.ut, .title)
    var appendStr = ""
    let titleAttr = NSMutableAttributedString(string: title, attributes: [.font: titleFont])
    let titleAttrBlankSpace = NSAttributedString(string: "   ", attributes: [.font: titleFont])
    for kind in data.sensitivity {
      titleAttr.append(titleAttrBlankSpace)
      appendStr += kind.label
    }
    if let flair = flairWithoutEmojis(str: data.link_flair_text)?.first, !flair.isEmpty {
      titleAttr.append(titleAttrBlankSpace)
      appendStr += flair
    }
    let append = NSMutableAttributedString(string: appendStr, attributes: [.font: scaledFont(((theme.titleText.size - 2) * 100) / 120, .semibold, .title)])
    if !appendStr.isEmpty {
      titleAttr.append(append)
      titleAttr.append(titleAttrBlankSpace)
    }
    ACC_titleHeight = round(titleAttr.boundingRect(with: CGSize(width: titleContentWidth, height: .infinity), options: [.usesLineFragmentOrigin], context: nil).height)

    if !body.isEmpty, !compact {
      let bodyFont = scaledFont(theme.bodyText.size, theme.bodyText.weight.ut, .body)
      ACC_bodyHeight = round(NSString(string: body).boundingRect(with: CGSize(width: contentWidth, height: (bodyFont.pointSize * 1.2) * 3), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: [.font: bodyFont], context: nil).height)
    }

    ACC_mediaSize.width = round(ACC_mediaSize.width)
    ACC_mediaSize.height = round(ACC_mediaSize.height)

    let ACC_SubDividerHeight = SubsNStuffLine.height

    let ACC_badgeHeight = postBadgeHeight(theme.badge, showAuthor: showAuthorOnPostLinks, dynamicTypeSize: dynamicTypeSize)

    let theresTitle = true
    let theresSelftext = !compact && !(data.selftext?.isEmpty ?? true)
    let theresSubDivider = !compact && theme.showDivider
    let theresBadge = true
    let elements = [theresTitle, theresSelftext, !compact && theresMedia, theresSubDivider, theresBadge]
    let ACC_allSpacingsHeight = Double(elements.filter(\.self).count - 1) * postGeneralSpacing

    return PostDimensions(
      contentWidth: contentWidth,
      compact: compact,
      compactMediaBelowTitle: compactMediaBelowTitle,
      theme: theme,
      titleSize: CGSize(width: titleContentWidth, height: ACC_titleHeight + 1),
      bodySize: !theresSelftext || compact ? nil : CGSize(width: contentWidth, height: ACC_bodyHeight),
      urlTagHeight: urlTagHeight,
      mediaSize: compact ? (ACC_mediaSize.width > 0 ? compactMediaSize : nil) : !theresMedia ? nil : CGSize(width: mediaWidth, height: ACC_mediaSize.height),
      dividerSize: compact ? nil : CGSize(width: contentWidth, height: ACC_SubDividerHeight),
      badgeSize: CGSize(width: contentWidth, height: ACC_badgeHeight),
      spacingHeight: ACC_allSpacingsHeight,
    )
  }
  return .zero
}

private func fullMediaSize(_ media: MediaExtractedType, contentWidth: CGFloat, mediaWidth: CGFloat, windowHeight: Double) -> CGSize {
  func fitted(_ size: CGSize) -> CGSize {
    let known = size.width > 0 && size.height > 0 ? size : CGSize(width: mediaWidth, height: mediaWidth)
    let height = mediaWidth * known.height / (known.width == 0 ? 1 : known.width)
    let limit = CachedDefaults[.PostLinkDefSettings].maxMediaHeightScreenPercentage
    return CGSize(width: mediaWidth, height: limit != 110 ? min(limit / 100 * windowHeight, height) : height)
  }

  switch media.shown {
  case let .imgs(images):
    let side = (mediaWidth - 8) / 2
    return switch images.count {
    case 0: .zero
    case 1: fitted(images[0].size)
    case 2: CGSize(width: mediaWidth, height: side)
    default: CGSize(width: mediaWidth, height: side * 2 + ImageMediaPost.gallerySpacing)
    }
  case let .video(video):
    return fitted(video.size)
  case .hosted:
    return CGSize(width: contentWidth, height: 100)
  case let .yt(video):
    return CGSize(width: contentWidth, height: contentWidth * video.size.height / video.size.width)
  case .link:
    return CGSize(width: contentWidth, height: PreviewLinkContentRaw.height)
  case .linked:
    return CGSize(width: contentWidth, height: RedditMediaPost.height)
  }
}

private func postBadgeHeight(_ badge: BadgeTheme, showAuthor: Bool, dynamicTypeSize: DynamicTypeSize) -> Double {
  let avatarHeight = badge.avatar.visible ? badge.avatar.size : 0
  let authorHeight = ContentTextScale.size(badge.authorText.size, relativeTo: .meta, dynamicTypeSize: dynamicTypeSize) * 1.2
  let statsHeight = ContentTextScale.size(badge.statsText.size, relativeTo: .meta, dynamicTypeSize: dynamicTypeSize) * 1.2
  return round(max(avatarHeight, (showAuthor ? authorHeight + BadgeView.authorStatsSpacing : 0) + statsHeight))
}
