import Defaults
import Foundation
import SwiftUI

let defaultAvatarTheme = AvatarTheme(size: 30, cornerRadius: 15, visible: true)

private func scheme(_ light: String, _ dark: String) -> ColorSchemes<ThemeColor> {
  .init(light: .init(hex: light), dark: .init(hex: dark))
}

let themeFontPrimary = scheme("000000", "D0D1D6")
let themeFontSecondary = scheme("666666", "94969D")
let themeFontTertiary = scheme("6E6F75", "8A8C93")
let themeCellBG = scheme("FFFFFF", "000000")
let themeBandColor = scheme("F2F3F7", "1A1A1A")
let themeAccentColor = scheme("007AFF", "2399FF")
let themeQuoteText = scheme("6B6E78", "9294A0")
let rainbowIndentColors: [ColorSchemes<ThemeColor>] = [
  scheme("F24336", "AF2E27"), scheme("FF922E", "B15610"), scheme("F9D141", "967727"), scheme("2D704C", "2D704C"),
  scheme("0D74DC", "1F68B1"), scheme("224688", "224688"), scheme("643B95", "643B95"),
]
let highContrastIndentColors: [ColorSchemes<ThemeColor>] = [
  scheme("D70015", "FF6961"), scheme("C93400", "FFB340"), scheme("A05A00", "FFD426"), scheme("248A3D", "30DB5B"),
  scheme("0040DD", "409CFF"), scheme("3634A3", "7D7AFF"), scheme("8944AB", "DA8FFF"),
]

private let highContrastSecondary = scheme("4D4D4D", "B4B6BC")
private let highContrastTertiary = scheme("505156", "ADAFB5")
private let highContrastDivider = scheme("8E8E93", "6A6F7A")

let highContrastPalette: [ColorSchemes<ThemeColor>: ColorSchemes<ThemeColor>] = {
  var palette: [ColorSchemes<ThemeColor>: ColorSchemes<ThemeColor>] = [
    themeFontSecondary: highContrastSecondary,
    themeFontTertiary: highContrastTertiary,
    defaultThemeDividerColor: highContrastDivider,
  ]
  struct Surfaces {
    var light: Set<String> = []
    var dark: Set<String> = []
    var minimum: Double
  }
  var backgrounds: [ColorSchemes<ThemeColor>: Surfaces] = [:]
  for preset in ThemePreset.all where preset.id != ThemePreset.highContrastID {
    for dark in preset.followsDarkBackground ? DarkBackground.allCases : [.dim] {
      let colors = preset.palette(dark)
      let surfaces = [colors.cellBG, colors.band, colors.listRow]
      for (grey, minimum) in [(colors.fontSecondary, 7.0), (colors.fontTertiary, 7.0), (colors.divider, 3.0)] {
        var entry = backgrounds[grey] ?? Surfaces(minimum: minimum)
        entry.light.formUnion(surfaces.map(\.light.hex))
        entry.dark.formUnion(surfaces.map(\.dark.hex))
        backgrounds[grey] = entry
      }
    }
  }
  for (grey, entry) in backgrounds {
    let start = palette[grey] ?? grey
    palette[grey] = .init(
      light: .init(hex: HexColor.readable(start.light.hex, on: Array(entry.light), minimum: entry.minimum)),
      dark: .init(hex: HexColor.readable(start.dark.hex, on: Array(entry.dark), minimum: entry.minimum)),
    )
  }
  return palette
}()

extension Color {
  static var secondaryText: Color {
    InMemoryTheme.shared.currentTheme.postLinks.theme.badge.statsText.color()
  }

  static var onAccent: Color {
    InMemoryTheme.shared.currentTheme.general.onAccentColor.color()
  }
}

let listSectionBGTheme: ColorSchemes<ThemeColor> = .init(light: .init(hex: "ffffff"), dark: .init(hex: "1C1C1E"))
let defaultBG = scheme("F2F3F7", "000000")
private let clearColor: ColorSchemes<ThemeColor> = .init(light: .init(hex: "ffffff", alpha: 0), dark: .init(hex: "ffffff", alpha: 0))
let defaultThemeDividerColor = scheme("CCCCCC", "323740")
let listDefaultBGImage: ColorSchemes<String> = .init(light: "helioNoBG", dark: "helioNoBG")
let defaultFancyDivider: LineTheme = .init(style: .fancy, thickness: 8, color: themeBandColor)
let defaultThemeBG: ThemeBG = .color(defaultBG)

let badgeTheme: BadgeTheme = defaultTheme.postLinks.theme.badge

enum DarkBackground: String, Codable, CaseIterable, Identifiable, Defaults.Serializable {
  case dim, black, pureBlack

  var id: String {
    rawValue
  }

  var label: String {
    switch self {
    case .dim: "Dim"
    case .black: "Black"
    case .pureBlack: "Pure Black"
    }
  }

  var tones: ThemeTones {
    switch self {
    case .dim:
      .init(cell: "20252F", band: "2B3039", listRow: "2B3039", background: "20252F", divider: "484E5B", secondaryText: "B4B6BC", tertiaryText: "9C9EA5", quoteText: "B4B6BC")
    case .black:
      .init(cell: "000000", band: "1A1A1A", listRow: "1C1C1E", background: "000000", divider: "323740", secondaryText: "94969D", tertiaryText: "8A8C93", quoteText: "9294A0")
    case .pureBlack:
      .init(cell: "000000", band: "000000", listRow: "000000", background: "000000", divider: "2C2C2E", secondaryText: "94969D", tertiaryText: "8A8C93", quoteText: "9294A0")
    }
  }
}

struct ThemeTones {
  var cell: String
  var band: String
  var listRow: String
  var background: String
  var divider: String
  var secondaryText: String
  var tertiaryText: String
  var quoteText: String
  var primaryText: String

  init(cell: String, band: String, listRow: String, background: String, divider: String, secondaryText: String, tertiaryText: String, quoteText: String, primaryText: String? = nil) {
    self.cell = cell
    self.band = band
    self.listRow = listRow
    self.background = background
    self.divider = divider
    self.secondaryText = secondaryText
    self.tertiaryText = tertiaryText
    self.quoteText = quoteText
    self.primaryText = primaryText ?? (HexColor.luminance(cell) < 0.18 ? themeFontPrimary.dark.hex : themeFontPrimary.light.hex)
  }

  static let light = ThemeTones(cell: "FFFFFF", band: "F2F3F7", listRow: "FFFFFF", background: "F2F3F7", divider: "CCCCCC", secondaryText: "666666", tertiaryText: "6E6F75", quoteText: "6B6E78")

  static func tintedLight(cell: String, band: String, divider: String, secondaryText: String = "4F5054", tertiaryText: String = "56575D") -> ThemeTones {
    .init(cell: cell, band: band, listRow: cell, background: band, divider: divider, secondaryText: secondaryText, tertiaryText: tertiaryText, quoteText: secondaryText)
  }

  static func tintedDark(cell: String, band: String, divider: String) -> ThemeTones {
    .init(cell: cell, band: band, listRow: band, background: cell, divider: divider, secondaryText: "B4B6BC", tertiaryText: "9C9EA5", quoteText: "B4B6BC")
  }
}

struct ThemePalette {
  var fontPrimary: ColorSchemes<ThemeColor>
  var fontSecondary: ColorSchemes<ThemeColor>
  var fontTertiary: ColorSchemes<ThemeColor>
  var cellBG: ColorSchemes<ThemeColor>
  var band: ColorSchemes<ThemeColor>
  var flairBackground: ColorSchemes<ThemeColor>
  var accent: ColorSchemes<ThemeColor>
  var quoteText: ColorSchemes<ThemeColor>
  var accentText: ColorSchemes<ThemeColor>?
  var upvoteText: ColorSchemes<ThemeColor>?
  var downvoteText: ColorSchemes<ThemeColor>?
  var scoreText: ColorSchemes<ThemeColor>?
  var divider: ColorSchemes<ThemeColor>
  var background: ColorSchemes<ThemeColor>
  var listRow: ColorSchemes<ThemeColor>
  var feedDivider: LineTheme
  var depthColors: [ColorSchemes<ThemeColor>]
  var titleFlair: PostLinkTheme.TitleFlair?

  init(accent: ColorSchemes<ThemeColor>, light: ThemeTones, dark: ThemeTones) {
    func pair(_ tone: KeyPath<ThemeTones, String>) -> ColorSchemes<ThemeColor> {
      scheme(light[keyPath: tone], dark[keyPath: tone])
    }
    fontPrimary = pair(\.primaryText)
    fontSecondary = pair(\.secondaryText)
    fontTertiary = pair(\.tertiaryText)
    cellBG = pair(\.cell)
    band = pair(\.band)
    flairBackground = band
    self.accent = accent
    quoteText = pair(\.quoteText)
    divider = pair(\.divider)
    background = pair(\.background)
    listRow = pair(\.listRow)
    feedDivider = .init(style: .fancy, thickness: 8, color: band)
    depthColors = rainbowIndentColors
  }

  static func standard(accent: ColorSchemes<ThemeColor> = themeAccentColor, dark: DarkBackground) -> ThemePalette {
    ThemePalette(accent: accent, light: .light, dark: dark.tones)
  }

  static let highContrast: ThemePalette = {
    var palette = ThemePalette.standard(dark: .black)
    palette.fontPrimary = scheme("000000", "FFFFFF")
    palette.fontSecondary = highContrastSecondary
    palette.fontTertiary = highContrastTertiary
    palette.divider = highContrastDivider
    palette.quoteText = palette.fontSecondary
    palette.accent = scheme("003CD0", "62ADFF")
    palette.accentText = palette.accent
    palette.upvoteText = scheme("8A2E00", "FFA066")
    palette.downvoteText = scheme("2E35A8", "ABAEFF")
    palette.scoreText = palette.fontSecondary
    palette.feedDivider = .init(style: .line, thickness: 1, color: palette.divider)
    palette.depthColors = highContrastIndentColors
    palette.titleFlair = .init(text: .init(hex: "FFFFFF"), background: .init(hex: "505156"), nsfwBackground: .init(hex: "A50E0E"))
    return palette
  }()

  var textAccent: ColorSchemes<ThemeColor> {
    if let accentText {
      return accentText
    }
    func readable(_ mode: KeyPath<ColorSchemes<ThemeColor>, ThemeColor>) -> ThemeColor {
      let surfaces = [cellBG, band, listRow, flairBackground].map { $0[keyPath: mode].hex }
      return .init(hex: HexColor.readable(accent[keyPath: mode].hex, on: surfaces, minimum: 4.5))
    }
    return .init(light: readable(\.light), dark: readable(\.dark))
  }

  var feedBadge: BadgeTheme {
    .init(
      avatar: AvatarTheme(size: 32, cornerRadius: 16, visible: false),
      authorText: .init(size: 14, color: fontSecondary, weight: .medium),
      subColor: fontSecondary,
      flairText: .init(size: 12, color: fontTertiary),
      flairBackground: flairBackground,
      statsText: .init(size: 13, color: fontSecondary), spacing: 8,
      forceSubsAsTags: false,
      upvoteText: upvoteText,
      downvoteText: downvoteText,
      newCommentsText: textAccent,
      scoreText: scoreText,
    )
  }

  var commentBadge: BadgeTheme {
    .init(
      avatar: AvatarTheme(size: 32, cornerRadius: 16, visible: false),
      authorText: .init(size: 14, color: fontPrimary, weight: .medium),
      subColor: textAccent,
      flairText: .init(size: 12, color: fontTertiary),
      flairBackground: flairBackground,
      statsText: .init(size: 14, color: fontTertiary), spacing: 8,
      forceSubsAsTags: false,
      upvoteText: upvoteText,
      downvoteText: downvoteText,
      newCommentsText: textAccent,
      scoreText: scoreText,
    )
  }
}

let defaultTheme = ThemePreset.standard.theme(.dim)

extension HelioTheme {
  init(palette: ThemePalette, id: String, metadata: HelioThemeMeta) {
    self.init(
      metadata: metadata,
      id: id,
      postLinks: .init(
        theme: .init(
          cornerRadius: 0,
          mediaCornerRadius: 10,
          innerPadding: .init(horizontal: 16, vertical: 14),
          outerHPadding: 0,
          stickyPostBorderColor: .init(thickness: 4, color: .init(light: .init(hex: "2FD058", alpha: 0.12), dark: .init(hex: "2FD058", alpha: 0.12))),
          titleText: .init(size: 17, color: palette.fontPrimary),
          bodyText: .init(size: 15, color: palette.fontSecondary),
          linespacing: 0,
          badge: palette.feedBadge,
          verticalElementsSpacing: 12,
          bg: .init(blurry: false, color: palette.cellBG),
          unseenType: .fade,
          unseenFadeOpacity: 1,
          compactSelftextPostLinkPlaceholderImg: .init(type: .icon, color: .init(light: .init(hex: "000000", alpha: 0.2), dark: .init(hex: "ffffff", alpha: 0.2))),
          showDivider: false,
          titleFlair: palette.titleFlair,
        ),
        spacing: 0,
        divider: palette.feedDivider,
        bg: .color(palette.background),
        stickyFilters: false,
        filterText: .init(size: 17, color: .init(light: .init(hex: "000000"), dark: .init(hex: "000000")), weight: .semibold),
        filterPadding: .init(horizontal: 6, vertical: 8),
        filterOpacity: 0.3,
      ),
      posts: .init(
        padding: .init(horizontal: 16, vertical: 12),
        spacing: 12,
        badge: palette.feedBadge,
        bg: .color(palette.cellBG),
        commentsDistance: 0,
        titleText: .init(size: 19, color: palette.fontPrimary, weight: .medium),
        bodyText: .init(size: 15, color: palette.fontPrimary),
        quoteText: palette.quoteText,
        linkText: palette.accentText,
        linespacing: 0,
        inlineFloatingPill: false,
      ),
      comments: .init(
        theme: .init(
          innerPadding: .init(horizontal: 15, vertical: 10),
          outerHPadding: 0,
          repliesSpacing: 0,
          indentCurve: 12,
          indentColor: palette.divider,
          indentColors: palette.depthColors,
          cornerRadius: 0,
          badge: palette.commentBadge,
          bodyText: .init(size: 15, color: palette.fontPrimary),
          quoteText: palette.quoteText,
          linkText: palette.accentText,
          bodyAuthorSpacing: 6,
          linespacing: 0,
          bg: palette.cellBG,
          loadMoreInnerPadding: .init(horizontal: 10, vertical: 6),
          loadMoreText: .init(size: 15, color: palette.textAccent, weight: .semibold),
          loadMoreBackground: palette.flairBackground,
          unseenDot: palette.accent,
        ),
        spacing: 0,
        divider: .init(style: .no, thickness: 1, color: palette.divider),
      ),
      lists: .init(
        bg: .color(palette.background),
        foreground: .init(blurry: false, color: palette.listRow),
        dividersColors: palette.divider,
      ),
      general: .init(
        navPanelBG: .init(blurry: true, color: clearColor),
        tabBarBG: .init(blurry: true, color: clearColor),
        floatingPanelsBG: .init(blurry: true, color: clearColor),
        modalsBG: .init(blurry: true, color: clearColor),
        accentColor: palette.accent,
      ),
    )
  }
}

struct ThemePreset: Identifiable {
  let id: String
  let name: String
  let description: String
  let followsDarkBackground: Bool
  let lightAndDark: Bool
  private let makePalette: (DarkBackground) -> ThemePalette

  init(id: String, name: String, description: String = "", followsDarkBackground: Bool, lightAndDark: Bool = true, palette: @escaping (DarkBackground) -> ThemePalette) {
    self.id = id
    self.name = name
    self.description = description
    self.followsDarkBackground = followsDarkBackground
    self.lightAndDark = lightAndDark
    makePalette = palette
  }

  func palette(_ dark: DarkBackground) -> ThemePalette {
    makePalette(dark)
  }

  func theme(_ dark: DarkBackground) -> HelioTheme {
    let palette = palette(dark)
    return HelioTheme(palette: palette, id: id, metadata: .init(name: name, description: description, color: palette.accent.light, icon: "paintbrush.fill", author: "Helio"))
  }

  private static func accent(_ id: String, _ name: String, _ light: String, _ dark: String) -> ThemePreset {
    ThemePreset(id: id, name: name, followsDarkBackground: true) { .standard(accent: scheme(light, dark), dark: $0) }
  }

  private static func tinted(_ id: String, _ name: String, accent: ColorSchemes<ThemeColor>, light: ThemeTones, dark: ThemeTones) -> ThemePreset {
    let palette = ThemePalette(accent: accent, light: light, dark: dark)
    return ThemePreset(id: id, name: name, followsDarkBackground: false) { _ in palette }
  }

  static let highContrastID = "highContrast"

  static let standard = ThemePreset(id: "default", name: "Default", followsDarkBackground: true) { .standard(dark: $0) }

  static let highContrast = ThemePreset(id: highContrastID, name: "High Contrast", description: "Stronger text and separators, always on.", followsDarkBackground: false) { _ in .highContrast }

  static let all = classic + gallery

  static let classic: [ThemePreset] = [
    .standard,
    accent("emerald", "Emerald", "01A200", "01A200"),
    accent("crimson", "Crimson", "FF0000", "FD0000"),
    accent("pumpkin", "Pumpkin", "FF6200", "F25D00"),
    accent("navy", "Navy", "0058B8", "0060C9"),
    accent("sky", "Sky", "00B5F2", "01ADE8"),
    accent("violet", "Violet", "8800FF", "9C2CFF"),
    accent("magenta", "Magenta", "FF00B2", "E800A2"),
    accent("walnut", "Walnut", "A74E00", "A74E00"),
    accent("graphite", "Graphite", "808286", "76787D"),
    accent("mint", "Mint", "37BB98", "62DFA7"),
    tinted(
      "solarized", "Solarized", accent: scheme("268BD2", "268BD2"),
      light: .tintedLight(cell: "FDF6E3", band: "E6DFCF", divider: "CCCCCC"),
      dark: .tintedDark(cell: "002B36", band: "003745", divider: "2E4A55"),
    ),
    tinted(
      "synthwave", "Synthwave", accent: scheme("C400A6", "FF00D8"),
      light: .tintedLight(cell: "CFD7E8", band: "BAC1D1", divider: "ABABAB", secondaryText: "3F4147", tertiaryText: "45474D"),
      dark: .tintedDark(cell: "061636", band: "081D47", divider: "484E5B"),
    ),
    tinted(
      "sunset", "Sunset", accent: scheme("FF6600", "FF7D00"),
      light: .tintedLight(cell: "FFE3D0", band: "F2D8C7", divider: "CCCCCC"),
      dark: .tintedDark(cell: "000F29", band: "12223D", divider: "323740"),
    ),
    tinted(
      "sepia", "Sepia", accent: scheme("B88023", "D3AC72"),
      light: .tintedLight(cell: "F1EAD9", band: "DBD5CA", divider: "CCCCCC"),
      dark: .tintedDark(cell: "211E1A", band: "38332C", divider: "4A443B"),
    ),
    tinted(
      "dracula", "Dracula", accent: scheme("9760FF", "AD81FF"),
      light: .tintedLight(cell: "F8F8F3", band: "EDEDE8", divider: "ABABAB"),
      dark: .tintedDark(cell: "1A1D29", band: "222636", divider: "484E5B"),
    ),
    .highContrast,
  ]

  static let removedTrueBlackID = "trueBlack"

  static func migrateRemovedPresets() {
    guard Defaults[.ThemesDefSettings].selectedThemeID == removedTrueBlackID else { return }
    Defaults[.darkBackground] = .pureBlack
    Defaults[.ThemesDefSettings].selectedThemeID = standard.id
  }
}

extension HelioTheme {
  static func selected(in settings: ThemesDefSettings, dark: DarkBackground) -> HelioTheme {
    if let preset = ThemePreset.all.first(where: { $0.id == settings.selectedThemeID }) {
      return preset.theme(dark)
    }
    return settings.themesPresets.first { $0.id == settings.selectedThemeID } ?? ThemePreset.standard.theme(dark)
  }
}
