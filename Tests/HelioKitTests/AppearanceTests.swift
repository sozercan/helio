import Defaults
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import HelioKit

struct ThemePresetTests {
  private func contrast(_ a: ThemeColor, _ b: ThemeColor) -> Double {
    func luminance(_ color: ThemeColor) -> Double {
      let value = Int(color.hex, radix: 16) ?? 0
      let channels = [(value >> 16) & 0xFF, (value >> 8) & 0xFF, value & 0xFF].map { channel -> Double in
        let c = Double(channel) / 255
        return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
      }
      return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
    }
    let (l1, l2) = (luminance(a), luminance(b))
    return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
  }

  private func strong(_ colors: ColorSchemes<ThemeColor>) -> ColorSchemes<ThemeColor> {
    func strong(_ color: ThemeColor) -> ThemeColor {
      .init(hex: color.highContrastHex ?? color.hex)
    }
    return .init(light: strong(colors.light), dark: strong(colors.dark))
  }

  private func everyBuiltInTheme() -> [(ThemePreset, HelioTheme)] {
    ThemePreset.all.flatMap { preset in DarkBackground.allCases.map { (preset, preset.theme($0)) } }
  }

  @Test func sheetsLiftOnlyDarkColors() {
    let grey = ColorSchemes<ThemeColor>(light: .init(hex: "20252F"), dark: .init(hex: "20252F"))
    func resolved(_ tone: ThemeTone, _ style: UIUserInterfaceStyle) -> UIColor {
      grey.uiColor(tone).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
    }
    #expect(resolved(ThemeSurface.sheet.page, .light) == resolved(.base, .light))
    #expect(resolved(ThemeSurface.window.page, .dark) == resolved(.base, .dark))
    #expect(HexColor.elevated("20252F", ThemeSurface.sheet.page) == "3C414B")
    #expect(HexColor.elevated("20252F", ThemeSurface.sheet.row) == "333842")
    #expect(HexColor.elevated("#20252F80", ThemeSurface.sheet.row) == "33384280")
    #expect(HexColor.elevated("1C1C1E", .elevatedPage) == "2C2C2E")
    #expect(HexColor.elevated("000000", .elevatedRow) == "1C1C1E")
  }

  @Test func presetsHaveDistinctIDsAndDefaultComesFirst() {
    let ids = ThemePreset.all.map(\.id)
    #expect(Set(ids).count == ids.count)
    #expect(ids.first == defaultTheme.fileID)
    #expect(ThemePreset.classic.last?.id == ThemePreset.highContrastID)
    #expect(ThemePreset.all.count == ThemePreset.classic.count + ThemePreset.gallery.count)
    #expect(!ids.contains(ThemePreset.removedTrueBlackID))
    #expect(ThemePreset.all.allSatisfy { !$0.name.isEmpty })
  }

  @Test func presetsSwitchWithoutARestart() {
    #expect(everyBuiltInTheme().allSatisfy { !$0.1.general.needsRestart(from: defaultTheme.general) })
    var opaqueBars = defaultTheme.general
    opaqueBars.tabBarBG.blurry = false
    #expect(opaqueBars.needsRestart(from: defaultTheme.general))
  }

  @Test func eachThemeTintsTheAppWithItsAccent() {
    let accents = ThemePreset.classic.map { $0.palette(.dim).accent }
    #expect(Set(accents).count == accents.count)
    for preset in ThemePreset.all {
      for dark in DarkBackground.allCases {
        let theme = preset.theme(dark)
        #expect(theme.general.accentColor == preset.palette(.dim).accent)
        #expect(theme.comments.theme.loadMoreText.color == preset.palette(dark).textAccent)
        #expect(theme.comments.theme.badge.subColor == theme.comments.theme.loadMoreText.color)
      }
    }
    #expect(defaultTheme.general.accentColor == themeAccentColor)
  }

  @Test func darkBackgroundChangesOnlyTheDarkColorsOfFollowingThemes() {
    for preset in ThemePreset.all {
      let themes = DarkBackground.allCases.map { preset.theme($0) }
      let cells = themes.map(\.postLinks.theme.bg.color)
      #expect(Set(cells.map(\.light)).count == 1)
      #expect((Set(cells.map(\.dark)).count == 1) == !preset.followsDarkBackground)
    }
    let standard = ThemePreset.standard
    #expect(standard.theme(.dim).postLinks.theme.bg.color.dark.hex == "20252F")
    #expect(standard.theme(.dim).postLinks.divider.color.dark.hex == "2B3039")
    #expect(standard.theme(.black).postLinks.theme.bg.color.dark.hex == "000000")
    let pureBlack = standard.theme(.pureBlack)
    for colors in [pureBlack.postLinks.theme.bg.color, pureBlack.lists.foreground.color, pureBlack.postLinks.divider.color, pureBlack.comments.theme.bg] {
      #expect(colors.dark.hex == "000000")
    }
    #expect(pureBlack.lists.bg == .color(.init(light: .init(hex: "F2F3F7"), dark: .init(hex: "000000"))))
    #expect(defaultTheme == standard.theme(.dim))
  }

  @Test(arguments: ThemePreset.all.map(\.id))
  func inlineVoteFillsStandOutOnThePostPage(id: String) throws {
    func hex(_ color: Color, _ style: UIUserInterfaceStyle) -> ThemeColor {
      var (r, g, b, a) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
      UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
      return ThemeColor(hex: String(format: "%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded())))
    }
    let preset = try #require(ThemePreset.all.first { $0.id == id })
    let white = ThemeColor(hex: "FFFFFF")
    for fill in [Color.upvoteText, Color.downvoteText] {
      let (light, dark) = (hex(fill, .light), hex(fill, .dark))
      #expect(contrast(white, light) >= 3 && contrast(white, dark) >= 3, "white arrow on \(light.hex)/\(dark.hex)")
      for background in DarkBackground.allCases {
        guard case let .color(page) = preset.theme(background).posts.bg else { continue }
        #expect(contrast(light, page.light) >= 3, "\(preset.id) \(light.hex) on \(page.light.hex)")
        if preset.id != "fairyFloss" {
          #expect(contrast(dark, page.dark) >= 3, "\(preset.id) \(background) \(dark.hex) on \(page.dark.hex)")
        }
      }
    }
  }

  @Test(arguments: ThemePreset.all.map(\.id).filter { $0 != ThemePreset.highContrastID })
  func builtInThemeTextMeetsAA(id: String) throws {
    let preset = try #require(ThemePreset.all.first { $0.id == id })
    for dark in DarkBackground.allCases {
      let theme = preset.theme(dark)
      let cell = theme.postLinks.theme.bg.color
      let feed = theme.postLinks.theme.badge
      let comment = theme.comments.theme
      let pairs: [(ColorSchemes<ThemeColor>, ColorSchemes<ThemeColor>)] = [
        (theme.postLinks.theme.titleText.color, cell), (theme.postLinks.theme.bodyText.color, cell),
        (feed.authorText.color, cell), (feed.statsText.color, cell), (feed.flairText.color, feed.flairBackground),
        (theme.posts.quoteText, cell), (comment.bodyText.color, comment.bg),
        (comment.badge.statsText.color, comment.bg), (comment.quoteText, comment.bg),
        (feed.statsText.color, theme.lists.foreground.color),
        (comment.loadMoreText.color, comment.loadMoreBackground), (comment.badge.subColor, comment.bg),
      ]
      for newComments in [feed.newCommentsText, comment.badge.newCommentsText] {
        let newComments = try #require(newComments)
        #expect(contrast(newComments.light, cell.light) >= 4.5, "\(preset.id) new comments light")
        #expect(contrast(newComments.dark, cell.dark) >= 4.5, "\(preset.id) \(dark) new comments")
      }
      let elevatedRow = ThemeColor(hex: HexColor.elevated(theme.lists.foreground.color.dark.hex, .elevatedRow))
      #expect(contrast(feed.statsText.color.dark, elevatedRow) >= 4.5, "\(preset.id) \(dark) secondary text on a sheet row")
      let onAccent = theme.general.onAccentColor
      #expect(contrast(onAccent.light, theme.general.accentColor.light) >= 3, "\(preset.id) label on light accent")
      #expect(contrast(onAccent.dark, theme.general.accentColor.dark) >= 3, "\(preset.id) label on dark accent")
      for (text, bg) in pairs {
        #expect(contrast(text.light, bg.light) >= 4.5, "\(preset.id) light \(text.light.hex) on \(bg.light.hex)")
        #expect(contrast(text.dark, bg.dark) >= 4.5, "\(preset.id) \(dark) \(text.dark.hex) on \(bg.dark.hex)")
      }
    }
  }

  @Test func labelsOnAccentButtonsMeetAA() {
    for preset in ThemePreset.all + ThemePreset.gallery {
      for dark in DarkBackground.allCases {
        let general = preset.theme(dark).general
        for mode in [\ColorSchemes<ThemeColor>.light, \.dark] {
          let fill = general.accentFill[keyPath: mode]
          #expect(contrast(general.onAccentColor[keyPath: mode], fill) >= 4.5, "\(preset.id) \(dark) label on \(fill.hex)")
        }
      }
    }
  }

  @Test func accentButtonsStayOpaqueUnderATranslucentAccent() {
    var general = ThemePreset.all[0].theme(.dim).general
    general.accentColor = .init(light: .init(hex: "767676", alpha: 0.8), dark: .init(hex: "767676", alpha: 0.8))
    #expect(general.accentFill.light.alpha == 1)
    #expect(general.accentFill.dark.alpha == 1)
  }

  @Test func galleryThemesKeepTheirTextAndAccentReadable() {
    #expect(ThemePreset.gallery.count >= 30)
    for preset in ThemePreset.gallery {
      #expect(!preset.followsDarkBackground)
      let palette = preset.palette(.dim)
      for mode in [\ColorSchemes<ThemeColor>.light, \.dark] {
        let cell = palette.cellBG[keyPath: mode].hex
        #expect(contrast(palette.fontPrimary[keyPath: mode], palette.cellBG[keyPath: mode]) >= 7, "\(preset.id) title on \(cell)")
        #expect(contrast(palette.accent[keyPath: mode], palette.cellBG[keyPath: mode]) >= 3, "\(preset.id) accent on \(cell)")
        #expect(contrast(palette.accent[keyPath: mode], palette.band[keyPath: mode]) >= 3, "\(preset.id) accent on its band")
      }
      if !preset.lightAndDark {
        #expect(palette.cellBG.light.hex == "FFFFFF")
      }
    }
  }

  @Test func readTitlesStandApartFromUnreadOnesInEveryGalleryTheme() {
    for preset in ThemePreset.gallery {
      let theme = preset.theme(.dim).postLinks.theme
      for mode in [\ColorSchemes<ThemeColor>.light, \.dark] {
        let title = theme.titleText.color[keyPath: mode]
        let read = theme.dimmedTitleColor[keyPath: mode]
        #expect(HexColor.lightnessGap(title.hex, read.hex) >= GalleryTones.minimumReadTitleGap, "\(preset.id) \(read.hex) beside \(title.hex)")
        #expect(contrast(read, theme.bg.color[keyPath: mode]) >= 4.5, "\(preset.id) \(read.hex) on its cell")
      }
    }
  }

  @Test func otherThemesKeepTheirSecondaryGreyForReadTitles() {
    for preset in ThemePreset.classic {
      for dark in DarkBackground.allCases {
        let theme = preset.theme(dark).postLinks.theme
        #expect(theme.readTitleColor == nil)
        #expect(theme.dimmedTitleColor == theme.badge.statsText.color)
      }
    }
  }

  @Test func increaseContrastReachesAAAOnEveryBuiltInTheme() {
    for (_, theme) in everyBuiltInTheme() where theme.fileID != ThemePreset.highContrastID {
      let cell = theme.postLinks.theme.bg.color
      for grey in [theme.postLinks.theme.badge.statsText.color, theme.comments.theme.badge.statsText.color, theme.posts.quoteText, theme.comments.theme.quoteText] {
        let strong = strong(grey)
        #expect(contrast(strong.light, cell.light) >= 7, "\(theme.id) \(strong.light.hex) on \(cell.light.hex)")
        #expect(contrast(strong.dark, cell.dark) >= 7, "\(theme.id) \(strong.dark.hex) on \(cell.dark.hex)")
      }
    }
  }

  @Test func increaseContrastSeparatorsReach3To1OnEveryBuiltInRow() {
    for (_, theme) in everyBuiltInTheme() where theme.fileID != ThemePreset.highContrastID {
      let divider = strong(theme.lists.dividersColors)
      let row = theme.lists.foreground.color
      #expect(contrast(divider.light, row.light) >= 3, "\(theme.id) \(divider.light.hex) on \(row.light.hex)")
      #expect(contrast(divider.dark, row.dark) >= 3, "\(theme.id) \(divider.dark.hex) on \(row.dark.hex)")
    }
  }

  @Test func increaseContrastStrengthensEveryBuiltInGrey() {
    for (_, theme) in everyBuiltInTheme() {
      for grey in [theme.postLinks.theme.badge.statsText.color, theme.comments.theme.badge.statsText.color, theme.posts.quoteText, theme.lists.dividersColors] {
        #expect((grey.light.highContrastHex != nil && grey.dark.highContrastHex != nil) == (theme.fileID != ThemePreset.highContrastID))
      }
    }
  }

  @Test func highContrastTextReachesAAAAndSeparators3To1() throws {
    let theme = ThemePreset.highContrast.theme(.dim)
    let cell = theme.postLinks.theme.bg.color
    let badge = theme.postLinks.theme.badge
    let texts = [theme.postLinks.theme.titleText.color, theme.postLinks.theme.bodyText.color, badge.authorText.color, badge.statsText.color, theme.comments.theme.bodyText.color, theme.comments.theme.badge.statsText.color, theme.comments.theme.badge.subColor]
    for text in texts {
      #expect(contrast(text.light, cell.light) >= 7)
      #expect(contrast(text.dark, cell.dark) >= 7)
    }
    #expect(contrast(badge.flairText.color.light, badge.flairBackground.light) >= 7)
    #expect(contrast(badge.flairText.color.dark, badge.flairBackground.dark) >= 7)
    for divider in [theme.lists.dividersColors, theme.comments.theme.indentColor] {
      #expect(contrast(divider.light, cell.light) >= 3)
      #expect(contrast(divider.dark, cell.dark) >= 3)
    }
    let row = theme.lists.foreground.color
    #expect(contrast(badge.statsText.color.light, row.light) >= 7)
    #expect(contrast(badge.statsText.color.dark, row.dark) >= 7)
    #expect(contrast(theme.lists.dividersColors.light, row.light) >= 3)
    #expect(contrast(theme.lists.dividersColors.dark, row.dark) >= 3)
    let feedDivider = theme.postLinks.divider
    #expect(feedDivider.style != .no)
    #expect(contrast(feedDivider.color.light, cell.light) >= 3)
    #expect(contrast(feedDivider.color.dark, cell.dark) >= 3)
    let comment = theme.comments.theme.bg
    #expect(!theme.comments.theme.indentColors.isEmpty)
    for bar in theme.comments.theme.indentColors {
      #expect(contrast(bar.light, comment.light) >= 3)
      #expect(contrast(bar.dark, comment.dark) >= 3)
    }
    for (quote, bg) in [(theme.posts.quoteText, cell), (theme.comments.theme.quoteText, comment)] {
      #expect(contrast(quote.light, bg.light) >= 7)
      #expect(contrast(quote.dark, bg.dark) >= 7)
    }
    for (link, bg) in [(theme.posts.linkText, cell), (theme.comments.theme.linkText, comment)] {
      let link = try #require(link)
      #expect(contrast(link.light, bg.light) >= 7)
      #expect(contrast(link.dark, bg.dark) >= 7)
    }
    for (badge, bg) in [(theme.postLinks.theme.badge, cell), (theme.comments.theme.badge, comment)] {
      for vote in [badge.upvoteText, badge.downvoteText] {
        let vote = try #require(vote)
        #expect(contrast(vote.light, bg.light) >= 7)
        #expect(contrast(vote.dark, bg.dark) >= 7)
      }
    }
    let score = try #require(theme.posts.badge.scoreText)
    #expect(contrast(score.light, cell.light) >= 7)
    #expect(contrast(score.dark, cell.dark) >= 7)
    for (badge, bg) in [(theme.postLinks.theme.badge, cell), (theme.comments.theme.badge, comment)] {
      let count = try #require(badge.newCommentsText)
      #expect(contrast(count.light, bg.light) >= 7)
      #expect(contrast(count.dark, bg.dark) >= 7)
    }
    let titleFlair = try #require(theme.postLinks.theme.titleFlair)
    #expect(titleFlair.text.alpha == 1 && titleFlair.background.alpha == 1)
    #expect(contrast(titleFlair.text, titleFlair.background) >= 7)
    let nsfw = try #require(titleFlair.nsfwBackground)
    #expect(nsfw.alpha == 1)
    #expect(contrast(titleFlair.text, nsfw) >= 7)
    let loadMore = theme.comments.theme
    #expect(contrast(loadMore.loadMoreText.color.light, loadMore.loadMoreBackground.light) >= 7)
    #expect(contrast(loadMore.loadMoreText.color.dark, loadMore.loadMoreBackground.dark) >= 7)
    #expect(contrast(theme.postLinks.theme.bodyText.color.light, cell.light) > contrast(defaultTheme.postLinks.theme.bodyText.color.light, cell.light))
  }

  @Test func standardThemesKeepTheClassicQuotesAndScores() {
    for dark in DarkBackground.allCases {
      let theme = ThemePreset.standard.theme(dark)
      #expect(theme.posts.quoteText.light.hex == "6B6E78")
      #expect(theme.comments.theme.quoteText == theme.posts.quoteText)
      #expect(theme.posts.linkText == nil)
      #expect(theme.comments.theme.linkText == nil)
      #expect(theme.postLinks.theme.badge.upvoteText == nil)
      #expect(theme.comments.theme.badge.downvoteText == nil)
      #expect(theme.postLinks.theme.badge.newCommentsText == theme.comments.theme.loadMoreText.color)
      #expect(theme.comments.theme.badge.newCommentsText == theme.comments.theme.loadMoreText.color)
      #expect(theme.posts.badge.scoreText == nil)
      #expect(theme.postLinks.theme.titleFlair == nil)
    }
    #expect(ThemePreset.standard.theme(.black).postLinks.theme.badge.statsText.color.dark.hex == "94969D")
    #expect(themeAccentColor == .init(light: .init(hex: "007AFF"), dark: .init(hex: "2399FF")))
  }

  @Test func theSelectedThemeIsABuiltInOneAnImportedOneOrTheDefault() throws {
    var imported = defaultTheme
    imported.id = .imported(UUID())
    imported.metadata.name = "Imported"
    var settings = ThemesDefSettings(themesPresets: [imported], selection: imported.id)
    #expect(HelioTheme.selected(in: settings, dark: .pureBlack) == imported)
    let sepia = try #require(ThemePreset.all.first { $0.id == "sepia" })
    settings.selection = .preset(sepia.id)
    #expect(HelioTheme.selected(in: settings, dark: .black) == sepia.theme(.black))
    settings.selection = .imported(UUID())
    #expect(HelioTheme.selected(in: settings, dark: .dim) == defaultTheme)
    #expect(HelioTheme.selected(in: settings, dark: .pureBlack) == ThemePreset.standard.theme(.pureBlack))
    #expect(HelioTheme.selected(in: ThemesDefSettings(), dark: .dim) == defaultTheme)
  }

  @Test func theRemovedTrueBlackThemeBecomesDefaultOnPureBlack() {
    let (savedThemes, savedDark) = (Defaults[.ThemesDefSettings], Defaults[.darkBackground])
    defer {
      Defaults[.ThemesDefSettings] = savedThemes
      Defaults[.darkBackground] = savedDark
    }
    Defaults[.darkBackground] = .dim
    Defaults[.ThemesDefSettings].selection = .preset(ThemePreset.removedTrueBlackID)
    ThemePreset.migrateRemovedPresets()
    #expect(Defaults[.ThemesDefSettings].selection == defaultTheme.id)
    #expect(Defaults[.darkBackground] == .pureBlack)
    Defaults[.darkBackground] = .black
    ThemePreset.migrateRemovedPresets()
    #expect(Defaults[.darkBackground] == .black)
  }
}

struct TextSizeAdjustmentTests {
  @Test func noAdjustmentKeepsTheSystemSize() {
    for size in DynamicTypeSize.allCases {
      #if targetEnvironment(macCatalyst)
        #expect(ContentTextScale.adjusted(size, by: 0) == .large)
      #else
        #expect(ContentTextScale.adjusted(size, by: 0) == size)
      #endif
    }
  }

  @Test func adjustmentMovesBySteps() {
    #expect(ContentTextScale.adjusted(.large, by: 1) == .xLarge)
    #expect(ContentTextScale.adjusted(.large, by: -3) == .xSmall)
    #expect(ContentTextScale.adjusted(.large, by: 5) == .accessibility2)
    #if targetEnvironment(macCatalyst)
      #expect(ContentTextScale.adjusted(.xxxLarge, by: 2) == .xxLarge)
    #else
      #expect(ContentTextScale.adjusted(.xxxLarge, by: 2) == .accessibility2)
    #endif
  }

  @Test func adjustmentStaysWithinDynamicTypeAndItsRange() {
    #expect(ContentTextScale.adjusted(.small, by: -3) == .xSmall)
    #if targetEnvironment(macCatalyst)
      #expect(ContentTextScale.adjusted(.accessibility4, by: 5) == .accessibility2)
    #else
      #expect(ContentTextScale.adjusted(.accessibility4, by: 5) == .accessibility5)
    #endif
    #expect(ContentTextScale.adjusted(.large, by: 40) == ContentTextScale.adjusted(.large, by: ContentTextScale.adjustmentRange.upperBound))
    #expect(ContentTextScale.adjusted(.large, by: -40) == .xSmall)
  }

  @Test func macScaleFollowsTheBodySizes() {
    #expect(ContentTextScale.macScale(.large) == 1)
    let scales = DynamicTypeSize.allCases.map(ContentTextScale.macScale)
    #expect(scales == scales.sorted())
    #expect(Set(scales).count == scales.count)
    #expect(ContentTextScale.macScale(.xxxLarge) == 23.0 / 17)
  }

  @Test func largerTextScalesContentText() {
    let title = defaultTheme.postLinks.theme.titleText.size
    let smaller = ContentTextScale.size(title, relativeTo: .title, dynamicTypeSize: ContentTextScale.adjusted(.large, by: -2))
    let larger = ContentTextScale.size(title, relativeTo: .title, dynamicTypeSize: ContentTextScale.adjusted(.large, by: 2))
    #expect(smaller < title)
    #expect(larger > title)
  }
}

@MainActor
struct TextSizeAndThemeRelayoutTests {
  private func post() -> Post {
    let post = Post(id: postSampleData.id)
    post.data = postSampleData
    return post
  }

  @Test func aLargerTextSizeSettingMeasuresTitlesTaller() throws {
    let saved = ContentTextScale.dynamicTypeSize
    defer { ContentTextScale.dynamicTypeSize = saved }
    ContentTextScale.dynamicTypeSize = .large
    let post = post()
    post.setupHelioData(contentWidth: 400, theme: defaultTheme, fetchAvatar: false)
    let before = try #require(post.helioData?.postDimensions.titleSize)

    ContentTextScale.dynamicTypeSize = ContentTextScale.adjusted(.large, by: 3)
    post.relayout(contentWidth: 400, theme: defaultTheme)
    let after = try #require(post.helioData?.postDimensions.titleSize)
    #expect(after.height > before.height)
  }

  @Test func aNewThemeDrawsTitlesInItsColor() throws {
    let saved = ContentTextScale.dynamicTypeSize
    defer { ContentTextScale.dynamicTypeSize = saved }
    ContentTextScale.dynamicTypeSize = .large
    let post = post()
    post.setupHelioData(contentWidth: 400, theme: defaultTheme, fetchAvatar: false)
    let before = try #require(post.helioData?.titleAttr)

    let highContrast = ThemePreset.highContrast.theme(.dim)
    post.relayout(contentWidth: 400, theme: highContrast)
    let after = try #require(post.helioData?.titleAttr)
    #expect(after !== before)
    #expect(post.helioData?.layoutTitleStyle == highContrast.postLinks.theme.titleStyle)

    post.relayout(contentWidth: 400, theme: highContrast)
    #expect(post.helioData?.titleAttr === after)

    var noFlairColor = highContrast
    noFlairColor.postLinks.theme.titleFlair = nil
    post.relayout(contentWidth: 400, theme: noFlairColor)
    #expect(post.helioData?.titleAttr !== after)
  }
}

struct VoteFillSymbolTests {
  @Test func activeVoteArrowsStayReadableOnLightFills() {
    #expect(Color(red: 1, green: 0.27, blue: 0).readableSymbolColor(in: .light) == .white)
    #expect(Color(red: 0.2, green: 0.4, blue: 1).readableSymbolColor(in: .dark) == .white)
    #expect(Color(red: 1, green: 0.75, blue: 0.5).readableSymbolColor(in: .dark) == .black)
    #expect(Color(red: 0.6, green: 0.8, blue: 1).readableSymbolColor(in: .dark) == .black)
  }
}
