import Foundation

struct PostLinkTheme: Codable, Hashable {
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

  var titleStyle: TitleStyle {
    .init(text: titleText, flair: titleFlair)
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
  init(from decoder: Decoder) throws {
    let t = defaultTheme.postLinks.theme
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.cornerRadius = try container.decodeIfPresent(CGFloat.self, forKey: .cornerRadius) ?? t.cornerRadius
    self.mediaCornerRadius = try container.decodeIfPresent(CGFloat.self, forKey: .mediaCornerRadius) ?? t.mediaCornerRadius
    self.innerPadding = try container.decodeIfPresent(ThemePadding.self, forKey: .innerPadding) ?? t.innerPadding
    self.outerHPadding = try container.decodeIfPresent(CGFloat.self, forKey: .outerHPadding) ?? t.outerHPadding
    self.stickyPostBorderColor = try container.decodeIfPresent(LineTheme.self, forKey: .stickyPostBorderColor) ?? t.stickyPostBorderColor
    self.titleText = try container.decodeIfPresent(ThemeText.self, forKey: .titleText) ?? t.titleText
    self.bodyText = try container.decodeIfPresent(ThemeText.self, forKey: .bodyText) ?? t.bodyText
    self.linespacing = try container.decodeIfPresent(CGFloat.self, forKey: .linespacing) ?? t.linespacing
    self.badge = try container.decodeIfPresent(BadgeTheme.self, forKey: .badge) ?? t.badge
    self.verticalElementsSpacing = try container.decodeIfPresent(CGFloat.self, forKey: .verticalElementsSpacing) ?? t.verticalElementsSpacing
    self.bg = try container.decodeIfPresent(ThemeForegroundBG.self, forKey: .bg) ?? t.bg
    self.unseenType = try container.decodeIfPresent(UnseenType.self, forKey: .unseenType) ?? t.unseenType
    self.unseenFadeOpacity = try container.decodeIfPresent(CGFloat.self, forKey: .unseenFadeOpacity) ?? t.unseenFadeOpacity
    self.compactSelftextPostLinkPlaceholderImg = try container.decodeIfPresent(CompactSelftextPostLinkPlaceholderImg.self, forKey: .compactSelftextPostLinkPlaceholderImg) ?? t.compactSelftextPostLinkPlaceholderImg
    self.showDivider = try container.decodeIfPresent(Bool.self, forKey: .showDivider) ?? t.showDivider
    self.titleFlair = try container.decodeIfPresent(TitleFlair.self, forKey: .titleFlair)
  }
}
