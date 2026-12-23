import Foundation

struct CommentsSectionTheme: ThemePart {
  @Boxed var theme: CommentTheme
  var spacing: CGFloat
  @Boxed var divider: LineTheme
}

struct CommentTheme: ThemePart {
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
  init(from decoder: Decoder, over base: Self) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.theme = try container.decode(.theme, over: base.theme)
    self.spacing = try container.decode(.spacing, over: base.spacing)
    self.divider = try container.decode(.divider, over: base.divider)
  }
}

extension CommentTheme {
  init(from decoder: Decoder, over base: Self) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.innerPadding = try container.decode(.innerPadding, over: base.innerPadding)
    self.outerHPadding = try container.decode(.outerHPadding, over: base.outerHPadding)
    self.repliesSpacing = try container.decode(.repliesSpacing, over: base.repliesSpacing)
    self.indentCurve = try container.decode(.indentCurve, over: base.indentCurve)
    self.indentColor = try container.decode(.indentColor, over: base.indentColor)
    self.indentColors = try container.decode(.indentColors, over: base.indentColors)
    self.cornerRadius = try container.decode(.cornerRadius, over: base.cornerRadius)
    self.badge = try container.decode(.badge, over: base.badge)
    self.bodyText = try container.decode(.bodyText, over: base.bodyText)
    self.quoteText = try container.decode(.quoteText, over: base.quoteText)
    self.linkText = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .linkText)
    self.bodyAuthorSpacing = try container.decode(.bodyAuthorSpacing, over: base.bodyAuthorSpacing)
    self.linespacing = try container.decode(.linespacing, over: base.linespacing)
    self.bg = try container.decode(.bg, over: base.bg)
    self.loadMoreInnerPadding = try container.decode(.loadMoreInnerPadding, over: base.loadMoreInnerPadding)
    self.loadMoreText = try container.decode(.loadMoreText, over: base.loadMoreText)
    self.loadMoreBackground = try container.decode(.loadMoreBackground, over: base.loadMoreBackground)
    self.unseenDot = try container.decode(.unseenDot, over: base.unseenDot)
  }
}
