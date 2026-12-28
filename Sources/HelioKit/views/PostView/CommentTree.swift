import SwiftUI

struct CommentRow: Identifiable, Equatable {
  enum Kind: Equatable {
    case rootTop
    case comment(Comment, hiddenReplyCount: Int, hasReplies: Bool)
    case more(MoreComments)
    case continueThread(from: ThingID?, depth: Int)
    case rootBottom(isLastRoot: Bool)

    static func == (lhs: Kind, rhs: Kind) -> Bool {
      switch (lhs, rhs) {
      case (.rootTop, .rootTop):
        true
      case let (.comment(l, lHidden, lHas), .comment(r, rHidden, rHas)):
        l === r && lHidden == rHidden && lHas == rHas
      case let (.more(l), .more(r)):
        l == r
      case let (.continueThread(lParent, lDepth), .continueThread(rParent, rDepth)):
        lParent == rParent && lDepth == rDepth
      case let (.rootBottom(l), .rootBottom(r)):
        l == r
      default:
        false
      }
    }
  }

  let id: String
  let kind: Kind
  let arrowKinds: [ArrowKind]
  let isRoot: Bool

  func isUnseen(in seenCommentIDs: Set<String>?) -> Bool {
    guard let seenCommentIDs, let comment else { return false }
    return !seenCommentIDs.contains(comment.identity.bareID)
  }

  var comment: Comment? {
    if case let .comment(comment, _, _) = kind {
      comment
    } else {
      nil
    }
  }
}

@MainActor
enum CommentTree {
  static func rows(for thread: CommentThread) -> [CommentRow] {
    rows(for: thread, hidden: .shared)
  }

  static func rows(for thread: CommentThread, hidden: HiddenContent) -> [CommentRow] {
    let blockedAuthors = hidden.currentBlockedAuthors
    let roots = thread.roots
    var out: [CommentRow] = []
    out.reserveCapacity(roots.count * 3)
    for (i, root) in roots.enumerated() {
      out.append(CommentRow(id: "\(root.id)-top", kind: .rootTop, arrowKinds: [], isRoot: true))
      append(root, in: thread, blockedAuthors: blockedAuthors, arrowKinds: [], into: &out)
      out.append(CommentRow(id: "\(root.id)-bottom", kind: .rootBottom(isLastRoot: i == roots.count - 1), arrowKinds: [], isRoot: true))
    }
    return out
  }

  private static func append(_ node: CommentNode, in thread: CommentThread, blockedAuthors: Set<String>, arrowKinds: [ArrowKind], into out: inout [CommentRow]) {
    func row(_ kind: CommentRow.Kind) -> CommentRow {
      CommentRow(id: node.id, kind: kind, arrowKinds: arrowKinds, isRoot: arrowKinds.isEmpty)
    }
    switch node {
    case let .more(more):
      out.append(row(.more(more)))
    case let .continueThread(parent, depth):
      out.append(row(.continueThread(from: parent, depth: depth)))
    case let .comment(comment):
      let replies = thread.replies(to: comment)
      let collapsed = comment.isCollapsed(blockedAuthors: blockedAuthors)
      out.append(row(.comment(comment, hiddenReplyCount: collapsed ? thread.replyCount(comment) : 0, hasReplies: !replies.isEmpty)))
      guard !collapsed else { return }
      let childArrows = arrowKinds.map(\.child)
      for (i, reply) in replies.enumerated() {
        append(reply, in: thread, blockedAuthors: blockedAuthors, arrowKinds: childArrows + [i == replies.count - 1 ? .curve : .straightCurve], into: &out)
      }
    }
  }
}

struct CommentTreeRowView: View, Equatable {
  static func == (lhs: CommentTreeRowView, rhs: CommentTreeRowView) -> Bool {
    lhs.row == rhs.row &&
      lhs.thread === rhs.thread &&
      lhs.post === rhs.post &&
      lhs.highlightID == rhs.highlightID &&
      lhs.unseen == rhs.unseen &&
      lhs.commentSwipeActions == rhs.commentSwipeActions
  }

  var row: CommentRow
  var thread: CommentThread
  var post: Post
  var highlightID: ThingID?
  var unseen: Bool
  var commentSwipeActions: SwipeActionsSet<CommentSwipe>
  @Environment(\.useTheme) private var selectedTheme

  var body: some View {
    let theme = selectedTheme.comments
    VStack(spacing: 0) {
      switch row.kind {
      case .rootTop:
        Spacer()
          .frame(maxWidth: .infinity, minHeight: theme.spacing / 2, maxHeight: theme.spacing / 2)
        Spacer()
          .frame(maxWidth: .infinity, minHeight: theme.theme.cornerRadius * 2, maxHeight: theme.theme.cornerRadius * 2, alignment: .top)
          .background(CommentBG(cornerRadius: theme.theme.cornerRadius, pos: .top).fill(theme.theme.bg()))
          .frame(maxWidth: .infinity, minHeight: theme.theme.cornerRadius, maxHeight: theme.theme.cornerRadius, alignment: .top)
          .clipped()
      case let .comment(comment, hiddenReplyCount, hasReplies):
        if let helioData = comment.helioData {
          CommentLinkContent(highlightID: highlightID, unseen: unseen, arrowKinds: row.arrowKinds, post: post, comment: comment, helioData: helioData, hiddenReplyCount: hiddenReplyCount, hasReplies: hasReplies, commentSwipeActions: commentSwipeActions)
            .if(row.isRoot) { view in
              view.anchorPreference(key: CommentUtils.AnchorsKey.self, value: .center) { [comment.id: $0] }
            }
        }
      case let .more(more):
        CommentLinkMore(arrowKinds: row.arrowKinds, more: more, thread: thread, post: post)
      case let .continueThread(parent, depth):
        CommentLinkFull(post: post, arrowKinds: row.arrowKinds, parent: parent, depth: depth)
      case let .rootBottom(isLastRoot):
        Spacer()
          .frame(maxWidth: .infinity, minHeight: theme.theme.cornerRadius * 2, maxHeight: theme.theme.cornerRadius * 2, alignment: .top)
          .background(CommentBG(cornerRadius: theme.theme.cornerRadius, pos: .bottom).fill(theme.theme.bg()))
          .frame(maxWidth: .infinity, minHeight: theme.theme.cornerRadius, maxHeight: theme.theme.cornerRadius, alignment: .bottom)
          .clipped()
        Spacer()
          .frame(maxWidth: .infinity, minHeight: theme.spacing / 2, maxHeight: theme.spacing / 2)
        if !isLastRoot {
          NiceDivider(divider: theme.divider)
        }
      }
    }
  }
}
