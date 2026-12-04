import Testing
@testable import HelioKit

@MainActor
struct PostPageTitleTests {
  @Test func thePageIsTitledBySubredditWithTheCommentCount() {
    let titles = PostView.navigationTitles(postSampleData)
    #expect(titles.title == "r/Apple")
    #expect(titles.subtitle == "42 comments")
  }

  @Test func aPostStillLoadingHasNoTitle() {
    let titles = PostView.navigationTitles(nil)
    #expect(titles.title.isEmpty)
    #expect(titles.subtitle.isEmpty)
  }

  @Test func mergesSeenCommentIDsWithoutDuplicatesOrSubstringCollisions() {
    #expect(Post.mergeSeenCommentIDs(existing: nil, adding: ["ab", "abc", "ab", ""]) == "ab,abc")
    #expect(Post.mergeSeenCommentIDs(existing: "abc,def", adding: ["ab", "def", "ghi"]) == "abc,def,ab,ghi")
    #expect(Post.mergeSeenCommentIDs(existing: "abc", adding: ["abc"]) == "abc")
  }
}
