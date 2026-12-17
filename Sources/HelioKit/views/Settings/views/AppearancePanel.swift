import Defaults
import SwiftUI

struct AppearancePanel: View {
  @Default(.AppearanceDefSettings) var appearanceDefSettings
  @Default(.ThemesDefSettings) private var themesDefSettings
  @Default(.contentTextSizeAdjustment) private var textSizeAdjustment
  @Default(.darkBackground) private var darkBackground

  @Environment(\.useTheme) private var theme

  var body: some View {
    List {
      Group {
        Section("Appearance") {
          Picker("Appearance", selection: $appearanceDefSettings.colorScheme) {
            ForEach(AppColorScheme.allCases, id: \.self) { scheme in
              Text(scheme.label).tag(scheme)
            }
          }
          .pickerStyle(.inline)
          .labelsHidden()
        }

        Section("Theme") {
          ForEach(ThemePreset.classic) { preset in
            PresetRow(preset: preset, darkBackground: darkBackground, selectedID: theme.id, secondaryText: secondaryText)
          }
        }

        Section {
          WSNavigationLink(.setting(.themeGallery), "More Themes", icon: "swatchpalette.fill")
          if let gallery = ThemePreset.gallery.first(where: { $0.id == theme.id }) {
            PresetRow(preset: gallery, darkBackground: darkBackground, selectedID: theme.id, secondaryText: secondaryText)
          }
        } footer: {
          Text("\(ThemePreset.gallery.count) themes based on popular editor color schemes, like Nord, Catppuccin and Tokyo Night.")
        }

        Section {
          Picker("Dark Background", selection: $darkBackground) {
            ForEach(DarkBackground.allCases) { option in
              Text(option.label).tag(option)
            }
          }
          .id("Dark Background")
          .pickerStyle(.inline)
          .labelsHidden()
        } header: {
          Text("Dark Background")
        } footer: {
          Text("Applies to Default and the accent color themes. Solarized, Synthwave, Sunset, Sepia, Dracula and High Contrast keep their own dark colors.")
        }

        let saved = themesDefSettings.themesPresets.filter { $0.id != defaultTheme.id }
        if !saved.isEmpty {
          Section("My Themes") {
            ForEach(saved) { saved in
              ThemeRow(name: saved.metadata.name, description: saved.metadata.description, cell: saved.postLinks.theme.bg.color, accent: saved.general.accentColor, selected: theme.id == saved.id, secondaryText: secondaryText) {
                select(saved.id)
              }
            }
          }
        }

        Section {
          TextSizeControl(adjustment: $textSizeAdjustment, titleSize: theme.postLinks.theme.titleText.size)
            .id("Text Size")
        } header: {
          Text("Text Size")
        } footer: {
          Text(TextSizeControl.footer)
        }
      }
      .themedListSection()
    }
    .themedListBG(theme.lists.bg)
    .navigationTitle("Appearance")
    .navigationBarTitleDisplayMode(.inline)
  }

  private var secondaryText: Color {
    theme.postLinks.theme.badge.statsText.color()
  }

  private func select(_ id: String) {
    themesDefSettings.selectedThemeID = id
  }
}

struct ThemeGalleryPanel: View {
  @Default(.darkBackground) private var darkBackground
  @Environment(\.useTheme) private var theme

  var body: some View {
    let secondaryText = theme.postLinks.theme.badge.statsText.color()
    List {
      Group {
        Section("Light & Dark") {
          ForEach(ThemePreset.gallery.filter(\.lightAndDark)) { preset in
            PresetRow(preset: preset, darkBackground: darkBackground, selectedID: theme.id, secondaryText: secondaryText)
          }
        }
        Section {
          ForEach(ThemePreset.gallery.filter { !$0.lightAndDark }) { preset in
            PresetRow(preset: preset, darkBackground: darkBackground, selectedID: theme.id, secondaryText: secondaryText)
          }
        } header: {
          Text("Dark")
        } footer: {
          Text("In light mode, these use the default light colors with the theme's accent.")
        }
      }
      .themedListSection()
    }
    .themedListBG(theme.lists.bg)
    .navigationTitle("More Themes")
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct PresetRow: View {
  let preset: ThemePreset
  let darkBackground: DarkBackground
  let selectedID: String
  let secondaryText: Color

  var body: some View {
    let palette = preset.palette(darkBackground)
    ThemeRow(name: preset.name, description: preset.description, cell: palette.cellBG, accent: palette.accent, selected: selectedID == preset.id, secondaryText: secondaryText) {
      Defaults[.ThemesDefSettings].selectedThemeID = preset.id
    }
  }
}

private struct ThemeRow: View {
  let name: String
  let description: String
  let cell: ColorSchemes<ThemeColor>
  let accent: ColorSchemes<ThemeColor>
  let selected: Bool
  let secondaryText: Color
  let select: () -> Void

  var body: some View {
    Button(action: select) {
      HStack(spacing: 14) {
        ThemeSwatch(cell: cell, accent: accent)
        VStack(alignment: .leading, spacing: 2) {
          Text(name)
          if !description.isEmpty {
            Text(description)
              .font(.subheadline)
              .foregroundStyle(secondaryText)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Image(systemName: "checkmark")
          .font(.body.weight(.semibold))
          .foregroundStyle(Color.accentColor)
          .opacity(selected ? 1 : 0)
          .accessibilityHidden(true)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
  }
}

private struct ThemeSwatch: View {
  let cell: ColorSchemes<ThemeColor>
  let accent: ColorSchemes<ThemeColor>
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    let border: Color = colorScheme == .dark ? .white.opacity(0.25) : .black.opacity(0.15)
    Circle()
      .fill(cell.cs(colorScheme).color())
      .overlay(Circle().fill(accent.cs(colorScheme).color()).padding(7))
      .overlay(Circle().strokeBorder(border, lineWidth: 1))
      .frame(width: 30, height: 30)
      .accessibilityHidden(true)
  }
}

private struct TextSizeControl: View {
  @Binding var adjustment: Int
  let titleSize: CGFloat

  static var footer: String {
    #if targetEnvironment(macCatalyst)
      "Sizes posts and comments."
    #else
      "Sizes posts and comments on top of the system text size, which Settings > Accessibility > Display & Text Size sets."
    #endif
  }

  private var value: Binding<Double> {
    Binding { Double(adjustment) } set: { adjustment = Int($0.rounded()) }
  }

  var body: some View {
    let range = ContentTextScale.adjustmentRange
    VStack(spacing: 8) {
      HStack(spacing: 12) {
        Image(systemName: "textformat.size.smaller")
          .accessibilityHidden(true)
        Slider(value: value, in: Double(range.lowerBound) ... Double(range.upperBound), step: 1) {
          Text("Text Size")
        }
        .accessibilityValue(Self.label(adjustment))
        Image(systemName: "textformat.size.larger")
          .accessibilityHidden(true)
      }
      HStack {
        Text("A post title at this size")
          .contentFont(titleSize, relativeTo: .title)
          .lineLimit(2)
          .animation(.default, value: adjustment)
        Spacer(minLength: 8)
        if adjustment != 0 {
          Button("Reset") { adjustment = 0 }
            .buttonStyle(.borderless)
        }
      }
    }
    .padding(.vertical, 4)
  }

  static func label(_ adjustment: Int) -> String {
    switch adjustment {
    case 0: "Default"
    case ..<0: "\(-adjustment) smaller"
    default: "\(adjustment) larger"
    }
  }
}
