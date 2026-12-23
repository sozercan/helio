import Foundation
import Testing
@testable import HelioKit

struct AuthorAndScoreTests {
  @Test func aDeletedAuthorHasNoProfile() throws {
    #expect(Author("[deleted]") == .deleted)
    #expect(Author.deleted.label == "[deleted]")
    #expect(Author.deleted.profile == nil)
    #expect(Author("placeholder_user").profile == .reddit(.user(User(name: "placeholder_user"))))
    #expect(try Nav.linkDestination(for: #require(URL(string: "https://www.reddit.com/user/%5Bdeleted%5D"))) == nil)
  }

  @Test func twoDeletedAuthorsAreNotTheSameUser() {
    #expect(!Author.deleted.isSameUser(as: .deleted))
    #expect(!Author("placeholder_user").isSameUser(as: nil))
    #expect(Author("placeholder_user").isSameUser(as: Author("Placeholder_User")))
  }

  @MainActor
  @Test func onlyOtherPeopleCanBeBlocked() throws {
    #expect(!PostModerationMenu.canBlock(.deleted, account: nil))
    #expect(PostModerationMenu.canBlock(Author("placeholder_user"), account: nil))
    let mine = try #require(ScreenAccount(RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant", userName: "placeholder_user")))
    #expect(!PostModerationMenu.canBlock(Author("Placeholder_User"), account: mine))
  }

  @MainActor
  @Test func canvasDoesNotReadAHiddenScore() throws {
    let shown = PostData.fixture(id: "abc")
    var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(shown)) as? [String: Any])
    json["hide_score"] = true
    let hidden = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
    let tile = CanvasTile(post: Post(id: "abc"), sub: Subreddit(name: "pics"), size: 100, theme: defaultTheme.postLinks.theme)
    #expect(hidden.displayedScore == .hidden)
    #expect(hidden.displayedScore.text == nil)
    #expect(tile.accessibilityValue(hidden).hasPrefix("Score hidden"))
    #expect(tile.accessibilityValue(shown).hasPrefix("\(formatBigNumber(shown.ups)) points"))
  }

  @Test func commentsKnowAHiddenScoreFromAMissingOne() throws {
    let hidden = try JSONDecoder().decode(CommentData.self, from: Data(#"{"id":"abc","author":"someone","body":"","ups":1,"score_hidden":true}"#.utf8))
    #expect(hidden.displayedScore == .hidden)
    let shown = try JSONDecoder().decode(CommentData.self, from: Data(#"{"id":"abc","author":"someone","body":"","ups":1}"#.utf8))
    #expect(shown.displayedScore == .shown(1))
    let none = try JSONDecoder().decode(CommentData.self, from: Data(#"{"id":"abc","author":"someone","body":""}"#.utf8))
    #expect(none.displayedScore == nil)
  }
}
