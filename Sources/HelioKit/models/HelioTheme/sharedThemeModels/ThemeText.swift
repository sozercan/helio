import Foundation

struct ThemeText: ThemePart {
  var size: CGFloat
  var color: ColorSchemes<ThemeColor>
  var weight: CodableFontWeight = .regular
}

extension ThemeText {
  init(from decoder: Decoder, over base: Self) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.size = try container.decode(.size, over: base.size)
    self.color = try container.decode(.color, over: base.color)
    self.weight = try container.decode(.weight, over: base.weight)
  }
}
