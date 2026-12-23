import Foundation
import SwiftUI
import Testing
import UIKit
@testable import HelioKit

struct ContentTextScaleTests {
  @Test(arguments: [ContentTextScale.Role.title, .body, .detail, .meta])
  func theDefaultTextSizeKeepsThemeSizes(role: ContentTextScale.Role) {
    for size: CGFloat in [12, 13, 15, 17, 19] {
      #expect(ContentTextScale.size(size, relativeTo: role, dynamicTypeSize: .large) == size)
    }
    let font = ContentTextScale.font(ofSize: 17, weight: .semibold, relativeTo: role, dynamicTypeSize: .large)
    #expect(font == UIFont.systemFont(ofSize: 17, weight: .semibold))
  }

  @Test func textGrowsWithTheTextSize() {
    let small = ContentTextScale.size(17, dynamicTypeSize: .xSmall)
    let large = ContentTextScale.size(17, dynamicTypeSize: .xxxLarge)
    let accessibility = ContentTextScale.size(17, dynamicTypeSize: .accessibility2)
    #expect(small < 17)
    #expect(large > 17)
    #expect(accessibility > large)
    #expect(ContentTextScale.size(17, dynamicTypeSize: .accessibility5) > accessibility)
    #if targetEnvironment(macCatalyst)
      #expect([small, large, accessibility] == [14, 23, 33])
    #endif
  }

  @Test func metaLinesStopGrowingAtTheirMaximum() {
    let maximum = ContentTextScale.size(13, relativeTo: .meta, dynamicTypeSize: ContentTextScale.Role.meta.maximum)
    #expect(maximum > ContentTextScale.size(13, relativeTo: .meta, dynamicTypeSize: .xxxLarge))
    #expect(ContentTextScale.size(13, relativeTo: .meta, dynamicTypeSize: .accessibility5) == maximum)
  }
}

@MainActor
struct DynamicTypeRelayoutTests {
  private var theme: HelioTheme {
    InMemoryTheme.shared.currentTheme
  }

  private func post() throws -> Post {
    let post = Post(id: postSampleData.id)
    post.data = postSampleData
    return post
  }

  @Test func aNewTextSizeMeasuresAndDrawsTheTitleAgain() throws {
    let saved = ContentTextScale.dynamicTypeSize
    defer { ContentTextScale.dynamicTypeSize = saved }
    ContentTextScale.dynamicTypeSize = .large

    let post = try post()
    post.setupHelioData(contentWidth: 400, theme: theme, fetchAvatar: false)
    let defaultTitle = try #require(post.helioData?.postDimensions.titleSize)
    let defaultAttr = try #require(post.helioData?.titleAttr)

    ContentTextScale.dynamicTypeSize = .accessibility2
    post.relayout(contentWidth: 400, theme: theme)
    let largeTitle = try #require(post.helioData?.postDimensions.titleSize)
    let largeAttr = try #require(post.helioData?.titleAttr)
    #expect(largeAttr !== defaultAttr)
    let font = try #require(largeAttr.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
    #expect(largeTitle.height > defaultTitle.height)
    #expect(font.pointSize > theme.postLinks.theme.titleText.size)
    #expect(post.helioData?.layoutDynamicTypeSize == .accessibility2)

    ContentTextScale.dynamicTypeSize = .large
    post.relayout(contentWidth: 400, theme: theme)
    #expect(post.helioData?.postDimensions.titleSize == defaultTitle)
  }

  @Test func theSameTextSizeKeepsTheLayout() throws {
    let saved = ContentTextScale.dynamicTypeSize
    defer { ContentTextScale.dynamicTypeSize = saved }
    ContentTextScale.dynamicTypeSize = .large

    let post = try post()
    post.setupHelioData(contentWidth: 400, theme: theme, fetchAvatar: false)
    post.helioData?.postDimensions = .zero
    post.relayout(contentWidth: 400, theme: theme)
    #expect(post.helioData?.postDimensions == .zero)
  }
}

struct AccessibilityLabelTests {
  @Test func spokenTimesSpellOutTheUnit() {
    let now = Int(Date().timeIntervalSince1970)
    #expect(spokenTimeSince(now - 60) == "1 minute ago")
    #expect(spokenTimeSince(now - 2 * 3600 - 5) == "2 hours ago")
    #expect(spokenTimeSince(now - 3 * 86400) == "3 days ago")
  }

  @Test func titlesReadTheirTags() {
    var data = postSampleData
    data.link_flair_text = "Discussion"
    data.over_18 = true
    #expect(postTitleAccessibilityLabel(data) == "\(data.title), NSFW, Discussion")
    data.link_flair_text = nil
    data.over_18 = false
    #expect(postTitleAccessibilityLabel(data) == data.title)
  }
}

struct IncreaseContrastTests {
  private func hex(_ color: UIColor, _ style: UIUserInterfaceStyle, _ contrast: UIAccessibilityContrast) -> String {
    let traits = UITraitCollection(traitsFrom: [UITraitCollection(userInterfaceStyle: style), UITraitCollection(accessibilityContrast: contrast)])
    var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
    color.resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
    return String(format: "%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
  }

  @Test func secondaryTextDarkensWithIncreaseContrast() {
    let theme = ThemePreset.standard.theme(.black)
    for colors in [theme.postLinks.theme.badge.statsText.color, theme.posts.quoteText, theme.comments.theme.quoteText] {
      let color = colors.uiColor()
      #expect(hex(color, .light, .normal) == colors.light.hex)
      #expect(hex(color, .dark, .normal) == colors.dark.hex)
      #expect(HexColor.contrast(hex(color, .light, .high), "FFFFFF") >= 7)
      #expect(HexColor.contrast(hex(color, .dark, .high), "000000") >= 7)
    }
  }

  @Test func anImportedThemeKeepsTheStrongerDefaultColors() throws {
    let plain = #"{"light":{"hex":"6B6E78","alpha":1},"dark":{"hex":"101010","alpha":1}}"#
    let theme = try JSONDecoder().decode(HelioTheme.self, from: Data(#"{"metadata":{},"posts":{"quoteText":\#(plain)}}"#.utf8))
    #expect(theme.posts.quoteText.light == defaultTheme.posts.quoteText.light)
    #expect(theme.posts.quoteText.dark == .init(hex: "101010"))
    #expect(theme.comments == defaultTheme.comments)
  }

  @Test func otherColorsDontChange() {
    let color = themeFontPrimary.uiColor()
    #expect(hex(color, .light, .high) == hex(color, .light, .normal))
    #expect(hex(color, .dark, .high) == hex(color, .dark, .normal))
  }
}
