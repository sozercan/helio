import Foundation

struct SubPostsListTheme: ThemePart {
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
  init(from decoder: Decoder, over base: Self) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.theme = try container.decode(.theme, over: base.theme)
    self.spacing = try container.decode(.spacing, over: base.spacing)
    self.divider = try container.decode(.divider, over: base.divider)
    self.bg = try container.decode(.bg, over: base.bg)
    self.stickyFilters = try container.decode(.stickyFilters, over: base.stickyFilters)
    self.filterText = try container.decode(.filterText, over: base.filterText)
    self.filterPadding = try container.decode(.filterPadding, over: base.filterPadding)
    self.filterOpacity = try container.decode(.filterOpacity, over: base.filterOpacity)
  }
}
