import Foundation

enum HexColor {
  private static func digits(_ hex: String) -> String {
    let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.hasPrefix("#") ? trimmed.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines) : trimmed
  }

  static func channels(_ hex: String) -> [Double] {
    let digits = digits(hex)
    let value = UInt64(digits, radix: 16) ?? 0
    let shifts: [UInt64] = digits.count == 8 ? [24, 16, 8, 0] : [16, 8, 0]
    return shifts.map { Double((value >> $0) & 0xFF) / 255 }
  }

  private static func string(_ channels: some Sequence<Double>) -> String {
    channels.map { String(format: "%02X", Int((min(1, $0) * 255).rounded())) }.joined()
  }

  static func luminance(_ hex: String) -> Double {
    let linear = channels(hex).map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
  }

  static func contrast(_ a: String, _ b: String) -> Double {
    let (l1, l2) = (luminance(a), luminance(b))
    return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
  }

  static func lightnessGap(_ a: String, _ b: String) -> Double {
    func lightness(_ hex: String) -> Double {
      let y = luminance(hex)
      return y > 0.008856 ? 116 * cbrt(y) - 16 : 903.3 * y
    }
    return abs(lightness(a) - lightness(b))
  }

  static func mix(_ a: String, _ b: String, _ amount: Double) -> String {
    string(zip(channels(a), channels(b)).map { $0 + ($1 - $0) * amount })
  }

  static func elevated(_ hex: String, _ tone: ThemeTone) -> String {
    let lift = switch tone {
    case .base: 0.0
    case .elevatedPage: 0.11
    case .elevatedRow: 0.075
    }
    return switch digits(hex).uppercased() {
    case _ where tone == .base: hex
    case "1C1C1E": "2C2C2E"
    case "000000": "1C1C1E"
    default: string(channels(hex).enumerated().map { $0 < 3 ? $1 + lift : $1 })
    }
  }

  static func readable(_ hex: String, on backgrounds: [String], minimum: Double) -> String {
    let darkest = backgrounds.map(luminance).min() ?? 0
    let lightest = backgrounds.map(luminance).max() ?? 1
    let target = (lightest + darkest) / 2 < 0.18 ? "FFFFFF" : "000000"
    for step in 0 ... 40 {
      let candidate = mix(hex, target, Double(step) / 40)
      if backgrounds.allSatisfy({ contrast(candidate, $0) >= minimum }) {
        return candidate
      }
    }
    return target
  }
}

struct GalleryTones {
  let background: String
  let surface: String
  let text: String
  let muted: String
  let accent: String

  static let minimumReadTitleGap = 10.0

  init(_ background: String, _ surface: String, text: String, muted: String, accent: String) {
    self.background = background
    self.surface = surface
    self.text = text
    self.muted = muted
    self.accent = accent
  }

  func tones(dark: Bool) -> ThemeTones {
    let listRow = dark ? surface : background
    let page = dark ? background : surface
    let surfaces = [background, surface]
    let rows = dark ? surfaces + [HexColor.elevated(listRow, .elevatedRow)] : surfaces
    let secondary = HexColor.readable(HexColor.mix(muted, text, 0.25), on: rows, minimum: 4.7)
    let tertiary = HexColor.readable(muted, on: surfaces, minimum: 4.6)
    let primary = HexColor.readable(text, on: surfaces, minimum: 7)
    return ThemeTones(
      cell: background,
      band: surface,
      listRow: listRow,
      background: page,
      divider: HexColor.mix(background, text, 0.2),
      secondaryText: secondary,
      tertiaryText: tertiary,
      quoteText: secondary,
      primaryText: primary,
      readTitle: HexColor.lightnessGap(primary, secondary) >= Self.minimumReadTitleGap ? secondary : tertiary,
    )
  }

  var readableAccent: String {
    HexColor.readable(accent, on: [background, surface], minimum: 3)
  }
}

extension ThemePreset {
  private static func gallery(_ id: String, _ name: String, light: GalleryTones? = nil, dark: GalleryTones) -> ThemePreset {
    let lightAccent = light?.readableAccent ?? HexColor.readable(dark.accent, on: ["FFFFFF", "F2F3F7"], minimum: 3)
    let palette = ThemePalette(
      accent: .init(light: .init(hex: lightAccent), dark: .init(hex: dark.readableAccent)),
      light: light?.tones(dark: false) ?? .light,
      dark: dark.tones(dark: true),
    )
    return ThemePreset(id: id, name: name, followsDarkBackground: false, lightAndDark: light != nil) { _ in palette }
  }

  static let gallery: [ThemePreset] = [
    gallery(
      "atomOne", "Atom One",
      light: .init("FAFAFA", "F0F0F1", text: "383A42", muted: "696C77", accent: "4078F2"),
      dark: .init("282C34", "21252B", text: "ABB2BF", muted: "7F848E", accent: "61AFEF"),
    ),
    gallery(
      "ayu", "Ayu",
      light: .init("FCFCFC", "F3F4F5", text: "5C6166", muted: "8A9199", accent: "FA8D3E"),
      dark: .init("0D1017", "131721", text: "BFBDB6", muted: "565B66", accent: "E6B450"),
    ),
    gallery("ayuMirage", "Ayu Mirage", dark: .init("242936", "1F2430", text: "CCCAC2", muted: "707A8C", accent: "FFCC66")),
    gallery(
      "catppuccin", "Catppuccin",
      light: .init("EFF1F5", "E6E9EF", text: "4C4F69", muted: "6C6F85", accent: "8839EF"),
      dark: .init("1E1E2E", "181825", text: "CDD6F4", muted: "A6ADC8", accent: "CBA6F7"),
    ),
    gallery("catppuccinMacchiato", "Catppuccin Macchiato", dark: .init("24273A", "1E2030", text: "CAD3F5", muted: "A5ADCB", accent: "C6A0F6")),
    gallery("cityLights", "City Lights", dark: .init("1D252C", "181E24", text: "B7C5D3", muted: "718CA1", accent: "5EC4FF")),
    gallery("cobalt2", "Cobalt2", dark: .init("193549", "122738", text: "FFFFFF", muted: "8DA4BA", accent: "FFC600")),
    gallery(
      "everforest", "Everforest",
      light: .init("FDF6E3", "F4F0D9", text: "5C6A72", muted: "939F91", accent: "8DA101"),
      dark: .init("2D353B", "232A2E", text: "D3C6AA", muted: "859289", accent: "A7C080"),
    ),
    gallery("fairyFloss", "Fairy Floss", dark: .init("5A5475", "464258", text: "F8F8F2", muted: "C2BAD9", accent: "FFB8D1")),
    gallery(
      "github", "GitHub",
      light: .init("FFFFFF", "F6F8FA", text: "1F2328", muted: "59636E", accent: "0969DA"),
      dark: .init("0D1117", "161B22", text: "E6EDF3", muted: "848D97", accent: "4493F8"),
    ),
    gallery("githubDimmed", "GitHub Dark Dimmed", dark: .init("22272E", "2D333B", text: "ADBAC7", muted: "768390", accent: "539BF5")),
    gallery(
      "gruvbox", "Gruvbox",
      light: .init("FBF1C7", "F2E5BC", text: "3C3836", muted: "7C6F64", accent: "AF3A03"),
      dark: .init("282828", "1D2021", text: "EBDBB2", muted: "928374", accent: "FE8019"),
    ),
    gallery(
      "gruvboxMaterial", "Gruvbox Material",
      light: .init("FBF1C7", "F4E8BE", text: "654735", muted: "928374", accent: "C35E0A"),
      dark: .init("292828", "1D2021", text: "D4BE98", muted: "928374", accent: "E78A4E"),
    ),
    gallery("halcyon", "Halcyon", dark: .init("1D2433", "171C28", text: "A2AABC", muted: "8695B7", accent: "FFCC66")),
    gallery(
      "horizon", "Horizon",
      light: .init("FDF0ED", "FADAD1", text: "1C1E26", muted: "6C6F93", accent: "DA103F"),
      dark: .init("1C1E26", "16161C", text: "D5D8DA", muted: "6C6F93", accent: "E95378"),
    ),
    gallery("darcula", "Darcula", dark: .init("2B2B2B", "3C3F41", text: "A9B7C6", muted: "808080", accent: "CC7832")),
    gallery(
      "kanagawa", "Kanagawa",
      light: .init("F2ECBC", "E7DBA0", text: "545464", muted: "8A8980", accent: "4D699B"),
      dark: .init("1F1F28", "16161D", text: "DCD7BA", muted: "727169", accent: "7E9CD8"),
    ),
    gallery("kanagawaDragon", "Kanagawa Dragon", dark: .init("181616", "12120F", text: "C5C9C5", muted: "737C73", accent: "8BA4B0")),
    gallery("laserwave", "LaserWave", dark: .init("27212E", "1F1A24", text: "FFFFFF", muted: "91889B", accent: "EB64B9")),
    gallery("materialDarker", "Material Darker", dark: .init("212121", "1A1A1A", text: "EEFFFF", muted: "848484", accent: "FF9800")),
    gallery("materialOcean", "Material Ocean", dark: .init("0F111A", "090B10", text: "8F93A2", muted: "717CB4", accent: "84FFFF")),
    gallery("materialPalenight", "Material Palenight", dark: .init("292D3E", "202331", text: "A6ACCD", muted: "676E95", accent: "C792EA")),
    gallery("monokai", "Monokai", dark: .init("272822", "1E1F1C", text: "F8F8F2", muted: "75715E", accent: "A6E22E")),
    gallery("monokaiPro", "Monokai Pro", dark: .init("2D2A2E", "221F22", text: "FCFCFA", muted: "939293", accent: "FF6188")),
    gallery("moonlight", "Moonlight", dark: .init("222436", "1E2030", text: "C8D3F5", muted: "7A88CF", accent: "C099FF")),
    gallery(
      "nightOwl", "Night Owl",
      light: .init("FBFBFB", "F0F0F0", text: "403F53", muted: "90A7B2", accent: "4876D6"),
      dark: .init("011627", "0B253A", text: "D6DEEB", muted: "637777", accent: "82AAFF"),
    ),
    gallery(
      "nord", "Nord",
      light: .init("ECEFF4", "E5E9F0", text: "2E3440", muted: "4C566A", accent: "5E81AC"),
      dark: .init("2E3440", "3B4252", text: "D8DEE9", muted: "7B88A1", accent: "88C0D0"),
    ),
    gallery("oneDarkPro", "One Dark Pro", dark: .init("282C34", "21252B", text: "ABB2BF", muted: "7F848E", accent: "C678DD")),
    gallery(
      "oxocarbon", "Oxocarbon",
      light: .init("FFFFFF", "F2F4F8", text: "393939", muted: "525252", accent: "0F62FE"),
      dark: .init("161616", "262626", text: "F2F4F8", muted: "8D8D8D", accent: "78A9FF"),
    ),
    gallery("poimandres", "Poimandres", dark: .init("1B1E28", "171922", text: "A6ACCD", muted: "767C9D", accent: "5DE4C7")),
    gallery(
      "rosePine", "Rosé Pine",
      light: .init("FAF4ED", "F2E9E1", text: "575279", muted: "797593", accent: "907AA9"),
      dark: .init("191724", "1F1D2E", text: "E0DEF4", muted: "908CAA", accent: "C4A7E7"),
    ),
    gallery("rosePineMoon", "Rosé Pine Moon", dark: .init("232136", "2A273F", text: "E0DEF4", muted: "908CAA", accent: "C4A7E7")),
    gallery("shadesOfPurple", "Shades of Purple", dark: .init("2D2B55", "1E1E3F", text: "FFFFFF", muted: "A599E9", accent: "FAD000")),
    gallery("snazzy", "Snazzy", dark: .init("282A36", "1E1F29", text: "EFF0EB", muted: "97979B", accent: "57C7FF")),
    gallery("mariana", "Mariana", dark: .init("303841", "2A3139", text: "D8DEE9", muted: "A6ACB9", accent: "6699CC")),
    gallery("synthwave84", "SynthWave '84", dark: .init("262335", "241B2F", text: "FFFFFF", muted: "848BBD", accent: "FF7EDB")),
    gallery(
      "tokyoNight", "Tokyo Night",
      light: .init("E1E2E7", "D0D5E3", text: "3760BF", muted: "6172B0", accent: "2E7DE9"),
      dark: .init("1A1B26", "16161E", text: "C0CAF5", muted: "565F89", accent: "7AA2F7"),
    ),
    gallery("tokyoNightStorm", "Tokyo Night Storm", dark: .init("24283B", "1F2335", text: "C0CAF5", muted: "565F89", accent: "BB9AF7")),
    gallery("tokyoNightMoon", "Tokyo Night Moon", dark: .init("222436", "1E2030", text: "C8D3F5", muted: "636DA6", accent: "82AAFF")),
    gallery(
      "visualStudio", "Visual Studio",
      light: .init("FFFFFF", "F3F3F3", text: "000000", muted: "6E7681", accent: "005FB8"),
      dark: .init("1E1E1E", "252526", text: "D4D4D4", muted: "858585", accent: "3794FF"),
    ),
  ]
}
