import Foundation
import Testing
@testable import HelioKit

struct HelioThemeTests {
  @Test func aViewHoldsAThemeAsAPointer() {
    #expect(MemoryLayout<HelioTheme>.size == MemoryLayout<Int>.size)
  }

  @Test func changingACopyLeavesTheOriginal() {
    var copy = defaultTheme
    copy.posts.spacing += 1
    copy.metadata.name = "Copy"
    #expect(copy.posts.spacing != defaultTheme.posts.spacing)
    #expect(defaultTheme.metadata.name != "Copy")
    #expect(copy != defaultTheme)
  }

  @Test func themesWithTheSamePartsAreEqual() {
    let rebuilt = HelioTheme(metadata: defaultTheme.metadata, id: defaultTheme.id, fileID: defaultTheme.fileID, postLinks: defaultTheme.postLinks, posts: defaultTheme.posts, comments: defaultTheme.comments, lists: defaultTheme.lists, general: defaultTheme.general)
    #expect(rebuilt == defaultTheme)
    #expect(rebuilt.hashValue == defaultTheme.hashValue)
    var changedBack = defaultTheme
    changedBack.posts.commentsDistance += 1
    changedBack.posts.commentsDistance -= 1
    #expect(changedBack == defaultTheme)
  }

  @Test func aPartialPartKeepsTheDefaultsOfItsRole() throws {
    let data = Data(#"""
    {"metadata":{"name":"Partial"},"comments":{"theme":{"badge":{"spacing":3,"statsText":{"size":20}}}},
     "postLinks":{"divider":{"thickness":2}},"general":{"accentColor":{"light":{"hex":"112233","alpha":1},"dark":{"hex":"445566","alpha":1}}}}
    """#.utf8)
    let theme = try JSONDecoder().decode(HelioTheme.self, from: data)
    var expected = defaultTheme
    expected.comments.theme.badge.spacing = 3
    expected.comments.theme.badge.statsText.size = 20
    expected.comments.theme.badge.newCommentsText = nil
    expected.postLinks.divider.thickness = 2
    expected.general.accentColor = .init(light: .init(hex: "112233"), dark: .init(hex: "445566"))
    #expect(theme.comments == expected.comments)
    #expect(theme.postLinks == expected.postLinks)
    #expect(theme.general == expected.general)
  }

  @Test func legacyThemesKeepDefaultsAndOmitAbsentOptionalFields() throws {
    let data = Data(#"{"metadata":{"name":"Saved"},"id":"saved","postLinks":{"theme":{"cornerRadius":11}}}"#.utf8)
    let theme = try JSONDecoder().decode(HelioTheme.self, from: data)
    #expect(theme.metadata.name == "Saved")
    #expect(theme.postLinks.theme.cornerRadius == 11)
    #expect(theme.postLinks.theme.titleFlair == nil)
    #expect(theme.posts == defaultTheme.posts)
    let encoded = try JSONEncoder().encode(theme)
    #expect(try JSONDecoder().decode(HelioTheme.self, from: encoded) == theme)
    let link = try JSONEncoder().encode(theme.postLinks.theme)
    let json = try #require(String(data: link, encoding: .utf8))
    #expect(!json.contains(#""titleFlair""#))
  }
}
