@testable import HelioKit

extension Post {
  convenience init(id: String) {
    self.init(id: id, subreddit: nil)
  }

  convenience init(data: PostData, sub: Subreddit? = nil, layoutScope: PostLayoutScope? = nil, contentWidth: Double = 400, theme: HelioTheme? = nil, fetchAvatar: Bool = true, fetchLinkMetadata: Bool? = nil) {
    self.init(data: data, account: nil, sub: sub, layoutScope: layoutScope, surface: .fixture(contentWidth), theme: theme, fetchAvatar: fetchAvatar, fetchLinkMetadata: fetchLinkMetadata)
  }

  func setupHelioData(contentWidth: Double = 400, theme: HelioTheme, fetchAvatar: Bool = true, fetchLinkMetadata: Bool? = nil) {
    setupHelioData(surface: .fixture(contentWidth), theme: theme, fetchAvatar: fetchAvatar, fetchLinkMetadata: fetchLinkMetadata)
  }

  func relayout(contentWidth: Double, theme: HelioTheme) {
    relayout(on: .fixture(contentWidth), theme: theme)
  }
}

extension PostSurface {
  static func fixture(_ width: Double = 400, windowHeight: Double = 844, displayScale: Double = 3) -> PostSurface {
    PostSurface(width: width, windowHeight: windowHeight, displayScale: displayScale)
  }
}

extension HelioKit.Comment {
  convenience init(data: CommentData) {
    self.init(data: data, account: nil)
  }
}

extension CommentItem {
  static func comment(_ id: String, body: String = "", author: String = "someone", collapsed: Bool = false, parent: ThingID? = nil, replies: [CommentItem] = []) -> CommentItem {
    var data = CommentData(id: id)
    data.author = author
    data.body = RedditMarkdown(body)
    data.collapsed = collapsed
    data.parent_id = parent?.fullname
    var children = ListingData<CommentItem>(after: nil, dist: nil, modhash: nil, geo_filter: nil)
    children.children = replies.map { ListingChild(kind: nil, data: $0) }
    data.replies = .second(Listing(kind: "Listing", data: children))
    return .comment(data)
  }

  static func more(_ id: String, under parent: ThingID, count: Int = 0, children: [String] = [], depth: Int = 1) -> CommentItem {
    .more(MoreComments(id: id, parent_id: parent.fullname, depth: depth, count: count, children: children))
  }
}

extension CommentThread {
  func comment(_ id: String) -> HelioKit.Comment {
    comments.first { $0.identity.bareID == id }!
  }
}
