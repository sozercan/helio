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

  var filteredSubreddits: Set<String> = []
  var content = ContentFilter.none
  let tally = Tally()

  var isEmpty: Bool {
    filteredSubreddits.isEmpty && content.isEmpty
  }

  func hides(_ data: PostData) -> Bool {
    filteredSubreddits.contains(data.subreddit.lowercased()) || content.hides(data)
  }

  func visible(_ datas: [PostData]) -> [PostData] {
    guard !isEmpty else { return datas }
    let shown = datas.filter { !hides($0) }
    tally.add(datas.count - shown.count)
    return shown
  }
}
