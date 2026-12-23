import Foundation

struct PostTheme: ThemePart {
  var padding: ThemePadding
  var spacing: CGFloat
  @Boxed var badge: BadgeTheme
  @Boxed var bg: ThemeBG
  var commentsDistance: CGFloat
  @Boxed var titleText: ThemeText
  @Boxed var bodyText: ThemeText
  @Boxed var quoteText: ColorSchemes<ThemeColor>
  @Boxed var linkText: ColorSchemes<ThemeColor>? = nil
  var linespacing: CGFloat
}

extension PostTheme {
  init(from decoder: Decoder, over base: Self) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.padding = try container.decode(.padding, over: base.padding)
    self.spacing = try container.decode(.spacing, over: base.spacing)
    self.badge = try container.decode(.badge, over: base.badge)
    self.bg = try container.decode(.bg, over: base.bg)
    self.commentsDistance = try container.decode(.commentsDistance, over: base.commentsDistance)
    self.titleText = try container.decode(.titleText, over: base.titleText)
    self.bodyText = try container.decode(.bodyText, over: base.bodyText)
    self.quoteText = try container.decode(.quoteText, over: base.quoteText)
    self.linkText = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .linkText)
    self.linespacing = try container.decode(.linespacing, over: base.linespacing)
  }
}
