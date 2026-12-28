import SwiftUI

struct MoreComments: Codable, Hashable {
  let id: String
  let parent_id: String
  let depth: Int
  var count: Int
  var children: [String]

  var rowID: String {
    "\(id)more"
  }
}

enum CommentItem: Codable, Hashable {
  case comment(CommentData)
  case more(MoreComments)

  private enum CodingKeys: String, CodingKey {
    case children
  }

  init(from decoder: Decoder) throws {
    if try decoder.container(keyedBy: CodingKeys.self).contains(.children) {
      self = try .more(MoreComments(from: decoder))
    } else {
      self = try .comment(CommentData(from: decoder))
    }
  }

  func encode(to encoder: Encoder) throws {
    switch self {
    case let .comment(data): try data.encode(to: encoder)
    case let .more(more): try more.encode(to: encoder)
    }
  }

  var parent: ThingID? {
    switch self {
    case let .comment(data): data.parent_id.flatMap { ThingID(fullname: $0) }
    case let .more(more): ThingID(fullname: more.parent_id)
    }
  }
}

enum CommentNode: Identifiable {
  case comment(Comment)
  case more(MoreComments)
  case continueThread(from: ThingID?, depth: Int)

  var id: String {
    switch self {
    case let .comment(comment): comment.id
    case let .more(more): more.rowID
    case let .continueThread(parent, _): "\(parent?.rowID ?? "root")-continue"
    }
  }

  var comment: Comment? {
    if case let .comment(comment) = self {
      comment
    } else {
      nil
    }
  }
}

@Observable
final class CommentThread {
  private typealias Replies = [ThingID?: [CommentNode]]
  private var replies: Replies = [:]

  init(_ items: [CommentItem] = [], account: RedditCredential.AuthorizationID? = nil, collapsed: CollapsedCommentStore = .init()) {
    add(items, under: nil, account: account, to: &replies)
    applyCollapsed(collapsed, to: replies)
  }

  var roots: [CommentNode] {
    replies[nil] ?? []
  }

  func replies(to comment: Comment) -> [CommentNode] {
    replies[comment.identity] ?? []
  }

  var comments: [Comment] {
    var comments: [Comment] = []
    visit { comment in
      comments.append(comment)
      return true
    }
    return comments
  }

  func visit(_ entersReplies: (Comment) -> Bool) {
    func walk(_ nodes: [CommentNode]) {
      for comment in nodes.lazy.compactMap(\.comment) where entersReplies(comment) {
        walk(replies(to: comment))
      }
    }
    walk(roots)
  }

  func path(to id: String) -> [Comment] {
    func find(in nodes: [CommentNode]) -> [Comment]? {
      for comment in nodes.lazy.compactMap(\.comment) {
        if comment.id == id {
          return [comment]
        }
        if let rest = find(in: replies(to: comment)) {
          return [comment] + rest
        }
      }
      return nil
    }
    return find(in: roots) ?? []
  }

  func replyCount(_ comment: Comment) -> Int {
    replies(to: comment).reduce(0) { total, node in
      switch node {
      case let .comment(reply): total + 1 + replyCount(reply)
      case let .more(more): total + more.count
      case .continueThread: total
      }
    }
  }

  @MainActor
  func insert(_ comment: Comment, under parent: ThingID?) {
    guard location(of: comment.id) == nil else { return }
    comment.helioData?.thread = self
    let nodes = replies[parent] ?? []
    replies[parent] = parent == nil ? [.comment(comment)] + nodes : nodes + [.comment(comment)]
  }

  @MainActor
  func removeLeaf(_ comment: Comment) -> Bool {
    guard replies(to: comment).isEmpty, let (parent, index) = location(of: comment.id) else { return false }
    replies[parent]?.remove(at: index)
    return true
  }

  func load(_ more: MoreComments, of post: Post, avatarSize: Double, sort: CommentSortOption = .confidence, account: RedditCredential?) async {
    guard let account else { return }
    let requested = Array(more.children.prefix(RedditAPI.moreChildrenLimit))
    guard let items = await RedditAPI.shared.fetchMoreReplies(comments: requested, moreID: more.rowID, postFullname: post.fullname, sort: sort, account: account) else { return }
    let loaded = await replace(more, asked: requested.count, with: items, account: account.authorizationID)
    Task(priority: .utility) {
      await RedditAPI.shared.updateCommentsWithAvatar(comments: loaded, avatarSize: avatarSize)
      await post.saveSeenComments(loaded.map(\.identity.bareID))
    }
  }

  @discardableResult
  func replace(_ more: MoreComments, asked: Int, with items: [CommentItem], account: RedditCredential.AuthorizationID?, collapsed: CollapsedCommentStore = .init()) async -> [Comment] {
    let parent = ThingID(fullname: more.parent_id)
    var loaded: Replies = [:]
    for item in items where item.parent != nil {
      add([item], under: item.parent, account: account, to: &loaded)
    }
    applyCollapsed(collapsed, to: loaded)
    return await MainActor.run { [loaded] in
      withAnimation { show(loaded, from: parent, inPlaceOf: more, asked: asked, received: items.count) }
    }
  }

  @MainActor
  private func show(_ loaded: Replies, from parent: ThingID?, inPlaceOf more: MoreComments, asked: Int, received: Int) -> [Comment] {
    guard let (place, index) = location(of: more.rowID) else { return [] }
    var known = Set(comments.map(\.identity))
    var added: [Comment] = []
    var shown = replies
    func new(_ nodes: [CommentNode]) -> [CommentNode] {
      nodes.filter { node in
        guard let comment = node.comment else { return true }
        guard comment.identity != parent, known.insert(comment.identity).inserted else { return false }
        added.append(comment)
        shown[comment.identity] = new(loaded[comment.identity] ?? [])
        return true
      }
    }
    var rest = more
    rest.children.removeFirst(min(asked, more.children.count))
    rest.count = max(0, more.count - received)
    let nodes = new(loaded[parent] ?? []) + (rest.children.isEmpty ? [] : [.more(rest)])
    shown[place]?.replaceSubrange(index ... index, with: nodes)
    replies = shown
    return added
  }

  private func location(of id: String) -> (parent: ThingID?, index: Int)? {
    for (parent, nodes) in replies {
      if let index = nodes.firstIndex(where: { $0.id == id }) {
        return (parent, index)
      }
    }
    return nil
  }

  private func add(_ items: [CommentItem], under parent: ThingID?, account: RedditCredential.AuthorizationID?, to replies: inout Replies) {
    var nested: [(ThingID, [CommentItem])] = []
    replies[parent, default: []] += items.map { item in
      switch item {
      case var .comment(data):
        if case let .second(listing) = data.replies {
          nested.append((data.identity, listing.data?.children?.compactMap(\.data) ?? []))
        }
        data.replies = nil
        data.body_html = nil
        let comment = Comment(data: data, account: account)
        comment.helioData?.thread = self
        return .comment(comment)
      case let .more(more):
        return more.id == "_" ? .continueThread(from: item.parent, depth: more.depth) : .more(more)
      }
    }
    for (parent, items) in nested {
      add(items, under: parent, account: account, to: &replies)
    }
  }

  private func applyCollapsed(_ store: CollapsedCommentStore, to replies: Replies) {
    let comments = replies.values.joined().compactMap(\.comment)
    let collapsed = store.load(comments.map(\.id))
    guard !collapsed.isEmpty else { return }
    for comment in comments {
      comment.helioData?.userCollapse = collapsed[comment.id]
    }
  }
}
