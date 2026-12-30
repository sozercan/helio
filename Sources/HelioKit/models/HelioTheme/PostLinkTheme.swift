import Foundation

struct PostLinkTheme: ThemePart {
  var cornerRadius: CGFloat
  var mediaCornerRadius: CGFloat
  var innerPadding: ThemePadding
  var outerHPadding: CGFloat
  @Boxed var stickyPostBorderColor: LineTheme
  @Boxed var titleText: ThemeText
  @Boxed var bodyText: ThemeText
  var linespacing: CGFloat
  @Boxed var badge: BadgeTheme
  var verticalElementsSpacing: CGFloat
  @Boxed var bg: ThemeForegroundBG
  var unseenType: UnseenType
  var unseenFadeOpacity: CGFloat
  @Boxed var compactSelftextPostLinkPlaceholderImg: CompactSelftextPostLinkPlaceholderImg
  var showDivider: Bool
  @Boxed var titleFlair: TitleFlair? = nil
  @Boxed var readTitleColor: ColorSchemes<ThemeColor>? = nil

  var titleStyle: TitleStyle {
    .init(text: titleText, flair: titleFlair)
  }

  var dimmedTitleColor: ColorSchemes<ThemeColor> {
    readTitleColor ?? badge.statsText.color
  }

  struct TitleFlair: Codable, Hashable {
    var text: ThemeColor
    var background: ThemeColor
    var nsfwBackground: ThemeColor?
  }

  struct TitleStyle: Hashable {
    let text: ThemeText
    let flair: TitleFlair?
  }

  struct CompactSelftextPostLinkPlaceholderImg: Codable, Hashable {
    var type: ImgType
    var color: ColorSchemes<ThemeColor>
    enum ImgType: String, Codable, Hashable {
      case helio, icon
    }
  }
}

extension PostLinkTheme {
  init(from decoder: Decoder, over base: Self) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.cornerRadius = try container.decode(.cornerRadius, over: base.cornerRadius)
    self.mediaCornerRadius = try container.decode(.mediaCornerRadius, over: base.mediaCornerRadius)
    self.innerPadding = try container.decode(.innerPadding, over: base.innerPadding)
    self.outerHPadding = try container.decode(.outerHPadding, over: base.outerHPadding)
    self.stickyPostBorderColor = try container.decode(.stickyPostBorderColor, over: base.stickyPostBorderColor)
    self.titleText = try container.decode(.titleText, over: base.titleText)
    self.bodyText = try container.decode(.bodyText, over: base.bodyText)
    self.linespacing = try container.decode(.linespacing, over: base.linespacing)
    self.badge = try container.decode(.badge, over: base.badge)
    self.verticalElementsSpacing = try container.decode(.verticalElementsSpacing, over: base.verticalElementsSpacing)
    self.bg = try container.decode(.bg, over: base.bg)
    self.unseenType = try container.decode(.unseenType, over: base.unseenType)
    self.unseenFadeOpacity = try container.decode(.unseenFadeOpacity, over: base.unseenFadeOpacity)
    self.compactSelftextPostLinkPlaceholderImg = try container.decode(.compactSelftextPostLinkPlaceholderImg, over: base.compactSelftextPostLinkPlaceholderImg)
    self.showDivider = try container.decode(.showDivider, over: base.showDivider)
    self.titleFlair = try container.decodeIfPresent(TitleFlair.self, forKey: .titleFlair)
    self.readTitleColor = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .readTitleColor)
  }
}
