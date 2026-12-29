import Foundation

struct SubPostsListTheme: ThemePart {
  @Boxed var theme: PostLinkTheme
  var spacing: CGFloat
  @Boxed var divider: LineTheme
  @Boxed var bg: ThemeBG
}

extension SubPostsListTheme {
  init(from decoder: Decoder, over base: Self) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.theme = try container.decode(.theme, over: base.theme)
    self.spacing = try container.decode(.spacing, over: base.spacing)
    self.divider = try container.decode(.divider, over: base.divider)
    self.bg = try container.decode(.bg, over: base.bg)
  }
}
