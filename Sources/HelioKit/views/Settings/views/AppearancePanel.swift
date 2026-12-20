import Defaults
import SwiftUI

struct AppearancePanel: View {
  @Default(.AppearanceDefSettings) private var appearance
  @Default(.contentTextSizeAdjustment) private var textSizeAdjustment
  @Default(.darkBackground) private var darkBackground
  @Environment(\.useTheme) private var theme

  var body: some View {
    List {
      Section {
        SchemePicker(selection: $appearance.colorScheme)
          .listRowBackground(Color.clear)
          .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 0, trailing: 12))
      }
      Section("Colors") {
        NavigationLink(value: Router.NavDest.setting(.themeGallery)) {
          LabeledContent("Theme") {
            HStack(spacing: 7) {
              ThemeSwatch(cell: theme.postLinks.theme.bg.color, accent: theme.general.accentColor)
              Text(theme.metadata.name)
                .foregroundStyle(Color.secondaryText)
            }
          }
        }
        if appearance.showsDarkBackground(themeID: theme.id) {
          Picker("Dark Background", selection: $darkBackground) {
            ForEach(DarkBackground.allCases) { option in
              Text(LocalizedStringKey(option.label)).tag(option)
            }
          }
          .id("Dark Background")
        }
      }
      .themedListSection()

      Section {
        TextSizeControl(adjustment: $textSizeAdjustment)
          .id("Text Size")
      } header: {
        HStack {
          Text("Text Size")
          Spacer()
          if textSizeAdjustment == 0 {
            Text("Default")
          } else {
            Button("Reset") { textSizeAdjustment = 0 }
          }
        }
      } footer: {
        Text("Text size applies to posts and comments.")
      }
      .themedListSection()
    }
    .themedListBG(theme.lists.bg)
    .navigationTitle("Appearance")
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct SchemePicker: View {
  @Binding var selection: AppColorScheme
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
    layout {
      ForEach([AppColorScheme.light, .system, .dark], id: \.self) { mode in
        let selected = selection == mode
        Button {
          selection = mode
        } label: {
          VStack(spacing: 10) {
            Image(mode == .dark ? "valleyNight" : "valleyDay")
              .resizable()
              .scaledToFit()
              .overlay {
                if mode == .system {
                  Image("valleyNight")
                    .resizable()
                    .mask {
                      HStack(spacing: 0) {
                        Color.clear
                        Color.black
                      }
                    }
                }
              }
              .clipShape(.rect(cornerRadius: 13))
              .overlay {
                if selected {
                  RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.accentColor, lineWidth: 2.5)
                    .padding(-4)
                }
              }
              .accessibilityHidden(true)
            HStack(spacing: 4) {
              if selected {
                Image(systemName: "checkmark.circle.fill")
                  .foregroundStyle(Color.accentColor)
                  .accessibilityHidden(true)
              }
              Text(LocalizedStringKey(mode.label))
                .fontWeight(selected ? .semibold : .regular)
                .fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline)
          }
          .frame(maxWidth: 180)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
    .frame(maxWidth: .infinity)
  }
}

struct ThemeGalleryPanel: View {
  @Default(.ThemesDefSettings) private var themesDefSettings
  @Default(.darkBackground) private var darkBackground
  @Environment(\.useTheme) private var theme

  var body: some View {
    let secondaryText = theme.postLinks.theme.badge.statsText.color()
    List {
      Group {
        let saved = themesDefSettings.themesPresets.filter { $0.id != defaultTheme.id }
        if !saved.isEmpty {
          Section("My Themes") {
            ForEach(saved) { saved in
              ThemeRow(name: saved.metadata.name, description: saved.metadata.description, cell: saved.postLinks.theme.bg.color, accent: saved.general.accentColor, selected: theme.id == saved.id, secondaryText: secondaryText) {
                themesDefSettings.selectedThemeID = saved.id
              }
            }
          }
        }

        Section("Classic") {
          ForEach(ThemePreset.classic) { preset in
            PresetRow(preset: preset, darkBackground: darkBackground, selectedID: theme.id, secondaryText: secondaryText)
          }
        }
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
    .navigationTitle("Themes")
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
  @Environment(\.useTheme) private var theme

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
      Divider()
      VStack(alignment: .leading, spacing: 9) {
        HStack(spacing: 6) {
          Image("valleyDay")
            .resizable().scaledToFill()
            .frame(width: 21, height: 21).clipShape(Circle())
            .accessibilityHidden(true)
          Text(verbatim: "r/Yosemite")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(theme.postLinks.theme.badge.subColor.color())
        }
        Text("When is the valley at its quietest?")
          .contentFont(theme.postLinks.theme.titleText.size, .semibold, relativeTo: .title)
        Text("Just before sunrise. You can hear the river from the trail.")
          .contentFont(theme.comments.theme.bodyText.size)
          .padding(.leading, 12)
          .overlay(alignment: .leading) {
            Capsule().fill(Color.accentColor).frame(width: 3)
          }
      }
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.vertical, 6)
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
