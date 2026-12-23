@testable import HelioKit

extension Post {
  convenience init(id: String) {
    self.init(id: id, subreddit: nil)
  }
}
