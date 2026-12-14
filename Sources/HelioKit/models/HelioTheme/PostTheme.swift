import Foundation

struct PostTheme: Codable, Hashable {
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
  init(from decoder: Decoder) throws {
    let t = defaultTheme.posts
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.padding = try container.decodeIfPresent(ThemePadding.self, forKey: .padding) ?? t.padding
    self.spacing = try container.decodeIfPresent(CGFloat.self, forKey: .spacing) ?? t.spacing
    self.badge = try container.decodeIfPresent(BadgeTheme.self, forKey: .badge) ?? t.badge
    self.bg = try container.decodeIfPresent(ThemeBG.self, forKey: .bg) ?? t.bg
    self.commentsDistance = try container.decodeIfPresent(CGFloat.self, forKey: .commentsDistance) ?? t.commentsDistance
    self.titleText = try container.decodeIfPresent(ThemeText.self, forKey: .titleText) ?? t.titleText
    self.bodyText = try container.decodeIfPresent(ThemeText.self, forKey: .bodyText) ?? t.bodyText
    self.quoteText = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .quoteText) ?? t.quoteText
    self.linkText = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .linkText)
    self.linespacing = try container.decodeIfPresent(CGFloat.self, forKey: .linespacing) ?? t.linespacing
  }
}
