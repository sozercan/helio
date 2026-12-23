@testable import HelioKit

extension Post {
  convenience init(id: String) {
    self.init(id: id, subreddit: nil)
  }

  convenience init(data: PostData, sub: Subreddit? = nil, layoutScope: PostLayoutScope? = nil, contentWidth: Double = .screenW, theme: HelioTheme? = nil, fetchAvatar: Bool = true, fetchLinkMetadata: Bool? = nil) {
    self.init(data: data, account: nil, sub: sub, layoutScope: layoutScope, contentWidth: contentWidth, theme: theme, fetchAvatar: fetchAvatar, fetchLinkMetadata: fetchLinkMetadata)
  }
}

extension HelioKit.Comment {
  convenience init(data: CommentData, kind: ThingID.Kind = .comment) {
    self.init(data: data, account: nil, kind: kind)
  }
}
