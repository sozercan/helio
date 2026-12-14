import Foundation

struct SubPostsListTheme: Codable, Hashable {
  @Boxed var theme: PostLinkTheme
  var spacing: CGFloat
  @Boxed var divider: LineTheme
  @Boxed var bg: ThemeBG
  var stickyFilters: Bool
  @Boxed var filterText: ThemeText
  var filterPadding: ThemePadding
  var filterOpacity: CGFloat
}

extension SubPostsListTheme {
  init(from decoder: Decoder) throws {
    let t = defaultTheme.postLinks
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.theme = try container.decodeIfPresent(PostLinkTheme.self, forKey: .theme) ?? t.theme
    self.spacing = try container.decodeIfPresent(CGFloat.self, forKey: .spacing) ?? t.spacing
    self.divider = try container.decodeIfPresent(LineTheme.self, forKey: .divider) ?? t.divider
    self.bg = try container.decodeIfPresent(ThemeBG.self, forKey: .bg) ?? t.bg
    self.stickyFilters = try container.decodeIfPresent(Bool.self, forKey: .stickyFilters) ?? t.stickyFilters
    self.filterText = try container.decodeIfPresent(ThemeText.self, forKey: .filterText) ?? t.filterText
    self.filterPadding = try container.decodeIfPresent(ThemePadding.self, forKey: .filterPadding) ?? t.filterPadding
    self.filterOpacity = try container.decodeIfPresent(CGFloat.self, forKey: .filterOpacity) ?? t.filterOpacity
  }
}
