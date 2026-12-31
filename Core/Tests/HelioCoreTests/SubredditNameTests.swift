import HelioCore
import Testing

struct SubredditNameTests {
  @Test(arguments: ["Swift", "swift", "r/swift", "R/Swift", "/r/swift/", " swift ", "/r/swift/new", "https://www.reddit.com/r/swift/?sort=new"])
  func everySpellingNamesTheSameSubreddit(raw: String) {
    #expect(SubredditName(raw) == SubredditName("swift"))
    #expect(SubredditName(raw)?.key == "swift")
  }

  @Test(arguments: ["", " ", "/", "r/", "/r/", "https://www.reddit.com/r/?sort=new"])
  func nothingIsNotAName(raw: String) {
    #expect(SubredditName(raw) == nil)
  }

  @Test(arguments: [
    ("Example_Sub42", "Example_Sub42"),
    ("/r/ExampleSub/", "ExampleSub"),
    (" \tExample_Sub42\n", "Example_Sub42"),
    ("CAFÉ_東京", "CAFÉ_東京"),
    ("Example_Sub42?sort=new", "Example_Sub42"),
    ("Example_Sub42#top", "Example_Sub42"),
    ("https://www.reddit.com/R/Example_Sub42/comments/abc?sort=new#top", "Example_Sub42"),
  ])
  func preservesSpellingAndLowercasesTheKey(raw: String, expected: String) {
    let subreddit = SubredditName(raw)
    #expect(subreddit?.name == expected)
    #expect(subreddit?.key == expected.lowercased())
  }
}
