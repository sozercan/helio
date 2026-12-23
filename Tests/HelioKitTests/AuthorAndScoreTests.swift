import Foundation
import Testing
@testable import HelioKit

struct AuthorAndScoreTests {
  @Test func aDeletedAuthorHasNoProfile() throws {
    #expect(Author("[deleted]") == .deleted)
    #expect(Author.deleted.label == "[deleted]")
    #expect(Author.deleted.profile == nil)
    #expect(Author("placeholder_user").profile == .reddit(.user(User(id: "placeholder_user"))))
    #expect(try Nav.linkDestination(for: #require(URL(string: "https://www.reddit.com/user/%5Bdeleted%5D"))) == nil)
  }

  @Test func twoDeletedAuthorsAreNotTheSameUser() {
    #expect(!Author.deleted.isSameUser(as: .deleted))
    #expect(!Author.user("placeholder_user").isSameUser(as: nil))
    #expect(Author.user("placeholder_user").isSameUser(as: Author("placeholder_user")))
  }

  @MainActor
  @Test func aDeletedAuthorCannotBeBlockedOrTagged() {
    #expect(!PostModerationMenu.canBlock(.deleted))
    #expect(PostModerationMenu.canBlock(.user("placeholder_user")))
  }

  @MainActor
  @Test func canvasDoesNotReadAHiddenScore() throws {
    let shown = PostData.fixture(id: "abc")
    var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(shown)) as? [String: Any])
    json["hide_score"] = true
    let hidden = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
    let tile = CanvasTile(post: Post(id: "abc"), sub: Subreddit(id: "pics"), size: 100, theme: defaultTheme.postLinks.theme)
    #expect(hidden.displayedScore == .hidden)
    #expect(hidden.displayedScore.text == nil)
    #expect(tile.accessibilityValue(hidden).hasPrefix("Score hidden"))
    #expect(tile.accessibilityValue(shown).hasPrefix("\(formatBigNumber(shown.ups)) points"))
  }

  @Test func commentsKnowAHiddenScoreFromAMissingOne() throws {
    let hidden = try JSONDecoder().decode(CommentData.self, from: Data(#"{"id":"abc","ups":1,"score_hidden":true}"#.utf8))
    #expect(hidden.displayedScore == .hidden)
    let shown = try JSONDecoder().decode(CommentData.self, from: Data(#"{"id":"abc","ups":1}"#.utf8))
    #expect(shown.displayedScore == .shown(1))
    let none = try JSONDecoder().decode(CommentData.self, from: Data(#"{"id":"abc"}"#.utf8))
    #expect(none.displayedScore == nil)
  }
}
