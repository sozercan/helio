import Foundation
import Testing
@testable import HelioKit

struct PolishTests {
  @Test func buildsMultiPathsAndNames() {
    #expect(RedditAPI.multiPath(owner: "someone", name: "tech") == "/user/someone/m/tech")
    #expect(RedditAPI.multiName(from: "My Tech News!") == "mytechnews")
    #expect(RedditAPI.multiName(from: "   ").isEmpty)
    #expect(RedditAPI.multiName(from: String(repeating: "a", count: 80)).count == 50)
  }

  @Test func decodesWikiPages() throws {
    let response = try JSONDecoder().decode(RedditAPI.WikiPageResponse.self, from: Data(##"{"kind":"wikipage","data":{"content_md":"# Welcome"}}"##.utf8))
    #expect(response.data?.content_md == "# Welcome")
  }
}
