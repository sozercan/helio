import Foundation

struct PostVisibility: Sendable {
  var filteredSubreddits: Set<String> = []
  var content = ContentFilter.none
  var hiddenPostIDs: Set<String> = []
  var blockedAuthors: Set<String> = []

  var isEmpty: Bool {
    filteredSubreddits.isEmpty && content.isEmpty && hiddenPostIDs.isEmpty && blockedAuthors.isEmpty
  }

  func hides(_ data: PostData) -> Bool {
    filteredSubreddits.contains(data.subreddit.lowercased())
      || content.hides(data)
      || hiddenPostIDs.contains(data.name)
      || blockedAuthors.contains(data.author.lowercased())
  }

  func hides(_ subreddit: SubredditData) -> Bool {
    content.hides(subreddit)
  }
}
