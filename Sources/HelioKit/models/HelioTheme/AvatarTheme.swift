import Foundation

struct AvatarTheme: ThemePart {
  var size: CGFloat
  var cornerRadius: CGFloat
  var visible: Bool
}

extension AvatarTheme {
  init(from decoder: Decoder, over base: Self) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.size = try container.decode(.size, over: base.size)
    self.cornerRadius = try container.decode(.cornerRadius, over: base.cornerRadius)
    self.visible = try container.decode(.visible, over: base.visible)
  }
}
