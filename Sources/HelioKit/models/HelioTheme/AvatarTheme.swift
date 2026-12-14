import Foundation

struct AvatarTheme: Codable, Hashable {
  var size: CGFloat
  var cornerRadius: CGFloat
  var visible: Bool
}

extension AvatarTheme {
  init(from decoder: Decoder) throws {
    let t = defaultAvatarTheme
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.size = try container.decodeIfPresent(CGFloat.self, forKey: .size) ?? t.size
    self.cornerRadius = try container.decodeIfPresent(CGFloat.self, forKey: .cornerRadius) ?? t.cornerRadius
    self.visible = try container.decodeIfPresent(Bool.self, forKey: .visible) ?? t.visible
  }
}
