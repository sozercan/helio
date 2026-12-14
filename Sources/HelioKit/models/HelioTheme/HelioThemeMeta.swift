import Foundation

struct HelioThemeMeta: Codable, Hashable {
  var name: String = randomWord()
  var description: String = ""
  var color: ThemeColor = .init(hex: "0B84FE")
  var icon: String = "paintbrush.fill"
  var author: String = ""
}

extension HelioThemeMeta {
  init(from decoder: Decoder) throws {
    let t = HelioThemeMeta()
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? t.name
    self.description = try container.decodeIfPresent(String.self, forKey: .description) ?? t.description
    self.color = try container.decodeIfPresent(ThemeColor.self, forKey: .color) ?? t.color
    self.icon = try container.decodeIfPresent(String.self, forKey: .icon) ?? t.icon
    self.author = try container.decodeIfPresent(String.self, forKey: .author) ?? t.author
  }
}
