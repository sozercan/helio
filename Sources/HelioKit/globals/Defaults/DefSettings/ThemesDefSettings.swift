import Defaults
import Foundation

struct ThemesDefSettings: Equatable, Hashable, Defaults.Serializable {
  var themesPresets: [HelioTheme] = []
  var selection: ThemeID = .preset(ThemePreset.standardID)
}

extension ThemesDefSettings: Codable {
  private enum CodingKeys: String, CodingKey {
    case themesPresets
    case selection = "selectedThemeID"
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    themesPresets = try Self.separatingCopies(container.decodeIfPresent([HelioTheme].self, forKey: .themesPresets) ?? [])
    if let saved = try container.decodeIfPresent(String.self, forKey: .selection) {
      selection = Self.selection(saved, in: themesPresets)
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(themesPresets, forKey: .themesPresets)
    let saved = switch selection {
    case let .preset(id): id
    case let .imported(id): id.uuidString
    }
    try container.encode(saved, forKey: .selection)
  }

  private static func separatingCopies(_ themes: [HelioTheme]) -> [HelioTheme] {
    var seen: Set<ThemeID> = []
    return themes.map { theme in
      var theme = theme
      var copy = 0
      while !seen.insert(theme.id).inserted {
        copy += 1
        theme.id = .imported(ThemeID.derived(fromFileID: theme.fileID, copy: copy))
      }
      return theme
    }
  }

  private static func selection(_ saved: String, in themes: [HelioTheme]) -> ThemeID {
    if ThemePreset.all.contains(where: { $0.id == saved }) {
      return .preset(saved)
    }
    let theme = themes.first { $0.id == UUID(uuidString: saved).map(ThemeID.imported) } ?? themes.first { $0.fileID == saved }
    return theme?.id ?? .preset(saved)
  }
}
