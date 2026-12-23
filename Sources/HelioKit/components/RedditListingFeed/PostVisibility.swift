import Foundation
import Synchronization

struct PostVisibility: Sendable {
  final class Tally: Sendable {
    private let hidden = Mutex(0)

    var count: Int {
      hidden.withLock { $0 }
    }

    func add(_ count: Int) {
      hidden.withLock { $0 += count }
    }
  }

  var filteredSubreddits: Set<SubredditName> = []
  var content = ContentFilter.none
  var hiddenPostIDs: Set<String> = []
  var blockedAuthors: Set<String> = []
  let tally = Tally()

  var isEmpty: Bool {
    filteredSubreddits.isEmpty && content.isEmpty && hiddenPostIDs.isEmpty && blockedAuthors.isEmpty
  }

  func hides(_ data: PostData) -> Bool {
    (!filteredSubreddits.isEmpty && SubredditName(data.subreddit).map(filteredSubreddits.contains) == true)
      || content.hides(data)
      || hiddenPostIDs.contains(data.name)
      || blockedAuthors.contains(data.author.lowercased())
  }

  func hides(_ subreddit: SubredditData) -> Bool {
    content.hides(subreddit)
  }

  func visible(_ datas: [PostData]) -> [PostData] {
    guard !isEmpty else { return datas }
    let shown = datas.filter { !hides($0) }
    tally.add(datas.count - shown.count)
    return shown
  }
}
