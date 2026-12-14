import Foundation

struct CommentsSectionTheme: Codable, Hashable {
  @Boxed var theme: CommentTheme
  var spacing: CGFloat
  @Boxed var divider: LineTheme
}

struct CommentTheme: Codable, Hashable {
  var innerPadding: ThemePadding
  var outerHPadding: CGFloat
  var repliesSpacing: CGFloat
  var indentCurve: CGFloat
  @Boxed var indentColor: ColorSchemes<ThemeColor>
  var indentColors: [ColorSchemes<ThemeColor>] = []
  var cornerRadius: CGFloat
  @Boxed var badge: BadgeTheme
  @Boxed var bodyText: ThemeText
  @Boxed var quoteText: ColorSchemes<ThemeColor>
  @Boxed var linkText: ColorSchemes<ThemeColor>? = nil
  var bodyAuthorSpacing: CGFloat
  var linespacing: CGFloat
  @Boxed var bg: ColorSchemes<ThemeColor>

  var loadMoreInnerPadding: ThemePadding
  @Boxed var loadMoreText: ThemeText
  @Boxed var loadMoreBackground: ColorSchemes<ThemeColor>

  @Boxed var unseenDot: ColorSchemes<ThemeColor>
}

extension CommentsSectionTheme {
  init(from decoder: Decoder) throws {
    let t = defaultTheme.comments
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.theme = try container.decodeIfPresent(CommentTheme.self, forKey: .theme) ?? t.theme
    self.spacing = try container.decodeIfPresent(CGFloat.self, forKey: .spacing) ?? t.spacing
    self.divider = try container.decodeIfPresent(LineTheme.self, forKey: .divider) ?? t.divider
  }
}

extension CommentTheme {
  init(from decoder: Decoder) throws {
    let t = defaultTheme.comments.theme
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.innerPadding = try container.decodeIfPresent(ThemePadding.self, forKey: .innerPadding) ?? t.innerPadding
    self.outerHPadding = try container.decodeIfPresent(CGFloat.self, forKey: .outerHPadding) ?? t.outerHPadding
    self.repliesSpacing = try container.decodeIfPresent(CGFloat.self, forKey: .repliesSpacing) ?? t.repliesSpacing
    self.indentCurve = try container.decodeIfPresent(CGFloat.self, forKey: .indentCurve) ?? t.indentCurve
    self.indentColor = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .indentColor) ?? t.indentColor
    self.indentColors = try container.decodeIfPresent([ColorSchemes<ThemeColor>].self, forKey: .indentColors) ?? t.indentColors
    self.cornerRadius = try container.decodeIfPresent(CGFloat.self, forKey: .cornerRadius) ?? t.cornerRadius
    self.badge = try container.decodeIfPresent(BadgeTheme.self, forKey: .badge) ?? t.badge
    self.bodyText = try container.decodeIfPresent(ThemeText.self, forKey: .bodyText) ?? t.bodyText
    self.quoteText = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .quoteText) ?? t.quoteText
    self.linkText = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .linkText)
    self.bodyAuthorSpacing = try container.decodeIfPresent(CGFloat.self, forKey: .bodyAuthorSpacing) ?? t.bodyAuthorSpacing
    self.linespacing = try container.decodeIfPresent(CGFloat.self, forKey: .linespacing) ?? t.linespacing
    self.bg = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .bg) ?? t.bg
    self.loadMoreInnerPadding = try container.decodeIfPresent(ThemePadding.self, forKey: .loadMoreInnerPadding) ?? t.loadMoreInnerPadding
    self.loadMoreText = try container.decodeIfPresent(ThemeText.self, forKey: .loadMoreText) ?? t.loadMoreText
    self.loadMoreBackground = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .loadMoreBackground) ?? t.loadMoreBackground
    self.unseenDot = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .unseenDot) ?? t.unseenDot
  }
}
