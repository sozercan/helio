enum InboxItem: Equatable {
  enum Reason: String {
    case commentReply = "comment_reply"
    case postReply = "post_reply"
    case mention = "username_mention"
  }

  struct Place: Equatable {
    let subreddit: String
    let postID: String
    let parent: ThingID?
  }

  case privateMessage(ThingID)
  case comment(ThingID, Reason?, in: Place?)

  init(_ data: MessageData) {
    let id = data.identity
    guard id.kind != .message else {
      self = .privateMessage(id)
      return
    }
    let place = data.context.flatMap(getPostId).flatMap { postID in
      data.subreddit.map { Place(subreddit: $0, postID: postID, parent: data.parent_id.flatMap { ThingID(fullname: $0) }) }
    }
    self = .comment(id, data.type.flatMap(Reason.init), in: place)
  }

  var threadInContext: Router.NavDest? {
    guard case let .comment(comment, _, place?) = self else { return nil }
    let highlight = place.parent.flatMap { $0.kind == .comment ? $0 : nil } ?? comment
    return .reddit(.postHighlighted(Post(id: place.postID, subreddit: place.subreddit), highlight))
  }
}
