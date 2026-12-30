import Defaults

struct CommentLinkDefSettings: Equatable, Hashable, Codable, Defaults.Serializable {
  var swipeActions = DEFAULT_COMMENT_SWIPE_ACTIONS
  var jumpNextCommentButtonLeft: Bool = true
}
