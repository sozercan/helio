import Foundation

enum LineTypeTheme: Codable, Hashable {
  case line, fancy, no
}

struct LineTheme: ThemePart {
  var style: LineTypeTheme = .no
  var thickness: CGFloat
  var color: ColorSchemes<ThemeColor>
}

extension LineTheme {
  init(from decoder: Decoder, over base: Self) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.style = try container.decode(.style, over: base.style)
    self.thickness = try container.decode(.thickness, over: base.thickness)
    self.color = try container.decode(.color, over: base.color)
  }
}
