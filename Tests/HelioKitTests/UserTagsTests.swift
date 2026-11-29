import Testing
@testable import HelioKit

@MainActor
struct UserTagsTests {
  @Test func storesTagsByNormalizedUsername() {
    var saved: [String: UserTag] = [:]
    let tags = UserTags(tags: [:], store: { saved = $0 })
    tags.setTag(UserTag(text: "  Helpful  ", tint: .green), for: "u/SomeOne")
    #expect(tags.tag(for: "someone")?.text == "Helpful")
    #expect(tags.tag(for: "SOMEONE")?.tint == .green)
    #expect(saved["someone"]?.text == "Helpful")
  }

  @Test func removesTagsAndIgnoresBlankText() {
    let tags = UserTags(tags: ["someone": UserTag(text: "Old", tint: .red)], store: nil)
    tags.setTag(UserTag(text: "   ", tint: .red), for: "someone")
    #expect(tags.tag(for: "someone") == nil)
    tags.setTag(UserTag(text: "New", tint: .blue), for: "someone")
    tags.setTag(nil, for: "someone")
    #expect(tags.tag(for: "someone") == nil)
  }

  @Test func capsTagLength() {
    let tags = UserTags(tags: [:], store: nil)
    tags.setTag(UserTag(text: String(repeating: "a", count: 60), tint: .gray), for: "someone")
    #expect(tags.tag(for: "someone")?.text.count == UserTag.maxLength)
  }

  @Test func picksUpTagsChangedOutsideTheStore() {
    let tags = UserTags(tags: ["someone": UserTag(text: "Old", tint: .red)], store: nil)
    tags.refresh(from: ["other": UserTag(text: "Imported", tint: .blue)])
    #expect(tags.tag(for: "someone") == nil)
    #expect(tags.tag(for: "other")?.text == "Imported")
  }
}
