import Foundation

enum ThemeBG: Codable, Hashable, Equatable {
  case color(ColorSchemes<ThemeColor>)
  case img(ColorSchemes<ThemeImage>)

  func movingImages(to importID: UUID) -> ThemeBG {
    guard case let .img(images) = self else { return self }
    return .img(.init(light: .init(name: images.light.name, importID: importID), dark: .init(name: images.dark.name, importID: importID)))
  }
}

struct ThemeImage: Codable, Hashable {
  var name: String
  var importID: UUID?

  static let folder = URL.applicationSupportDirectory.appending(path: "Helio/Themes", directoryHint: .isDirectory)

  var url: URL {
    guard let importID else { return .documentsDirectory.appending(path: name) }
    return Self.folder.appending(path: importID.uuidString).appending(path: name)
  }
}

extension ThemeImage {
  private enum CodingKeys: String, CodingKey {
    case name, importID
  }

  init(from decoder: Decoder) throws {
    if let name = try? decoder.singleValueContainer().decode(String.self) {
      self.init(name: name)
      return
    }
    let container = try decoder.container(keyedBy: CodingKeys.self)
    try self.init(name: container.decode(String.self, forKey: .name), importID: container.decode(UUID.self, forKey: .importID))
  }

  func encode(to encoder: Encoder) throws {
    guard let importID else {
      var container = encoder.singleValueContainer()
      try container.encode(name)
      return
    }
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(name, forKey: .name)
    try container.encode(importID, forKey: .importID)
  }
}
