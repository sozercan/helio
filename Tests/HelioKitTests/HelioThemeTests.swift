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
