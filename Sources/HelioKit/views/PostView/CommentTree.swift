import SwiftUI

struct CommentRow: Identifiable, Equatable {
  enum Kind: Equatable {
    case rootTop
    case comment(hiddenReplyCount: Int)
    case more(parent: Comment?)
    case continueThread
    case rootBottom(isLastRoot: Bool)

    static func == (lhs: Kind, rhs: Kind) -> Bool {
      switch (lhs, rhs) {
      case (.rootTop, .rootTop), (.continueThread, .continueThread):
        true
      case let (.comment(l), .comment(r)):
        l == r
      case let (.more(l), .more(r)):
        l === r
      case let (.rootBottom(l), .rootBottom(r)):
        l == r
      default:
        false
      }
    }
  }

  let id: String
  let kind: Kind
  let comment: Comment
  let arrowKinds: [ArrowKind]
  let isRoot: Bool

  static func == (lhs: CommentRow, rhs: CommentRow) -> Bool {
    lhs.id == rhs.id &&
      lhs.kind == rhs.kind &&
      lhs.comment === rhs.comment &&
      lhs.arrowKinds == rhs.arrowKinds &&
      lhs.isRoot == rhs.isRoot
  }
}

enum CommentTree {
  static func rows(for roots: [Comment]) -> [CommentRow] {
    var out: [CommentRow] = []
    out.reserveCapacity(roots.count * 3)
    for (i, root) in roots.enumerated() {
      out.append(CommentRow(id: "\(root.id)-top", kind: .rootTop, comment: root, arrowKinds: [], isRoot: true))
      append(root, parent: nil, arrowKinds: [], into: &out)
      out.append(CommentRow(id: "\(root.id)-bottom", kind: .rootBottom(isLastRoot: i == roots.count - 1), comment: root, arrowKinds: [], isRoot: true))
    }
    return out
  }

  private static func append(_ comment: Comment, parent: Comment?, arrowKinds: [ArrowKind], into out: inout [CommentRow]) {
    guard let data = comment.data else { return }
    let isRoot = parent == nil

    if comment.kind == "more" {
      let row = data.id == "_"
        ? CommentRow(id: "\(parent?.id ?? "root")-continue", kind: .continueThread, comment: comment, arrowKinds: arrowKinds, isRoot: isRoot)
        : CommentRow(id: comment.id, kind: .more(parent: parent), comment: comment, arrowKinds: arrowKinds, isRoot: isRoot)
      out.append(row)
      return
    }

    let children = comment.childrenHelio
    let collapsed = data.collapsed ?? false
    out.append(CommentRow(id: comment.id, kind: .comment(hiddenReplyCount: collapsed ? replyCount(children) : 0), comment: comment, arrowKinds: arrowKinds, isRoot: isRoot))
    guard !collapsed else { return }

    let childArrows = arrowKinds.map(\.child)
    for (i, child) in children.enumerated() {
      append(child, parent: comment, arrowKinds: childArrows + [i == children.count - 1 ? .curve : .straightCurve], into: &out)
    }
  }

  static func replyCount(_ comments: [Comment]) -> Int {
    comments.reduce(0) { total, comment in
      total + (comment.kind == "more" ? (comment.data?.count ?? 0) : 1 + replyCount(comment.childrenHelio))
    }
  }
}

struct CommentTreeRowView: View, Equatable {
  static func == (lhs: CommentTreeRowView, rhs: CommentTreeRowView) -> Bool {
    lhs.row == rhs.row &&
      lhs.post === rhs.post &&
      lhs.postFullname == rhs.postFullname &&
      lhs.highlightID == rhs.highlightID &&
      lhs.seenComments == rhs.seenComments &&
      lhs.collapseAutoModerator == rhs.collapseAutoModerator &&
      lhs.commentSwipeActions == rhs.commentSwipeActions
  }

  var row: CommentRow
  var post: Post
  var postFullname: String
  var highlightID: String?
  var seenComments: String?
  var collapseAutoModerator: Bool
  var commentSwipeActions: SwipeActionsSet<CommentSwipe>
  @Binding var comments: [Comment]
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
      case let .comment(hiddenReplyCount):
        if let helioData = row.comment.helioData {
          CommentLinkContent(highlightID: highlightID, seenComments: seenComments, arrowKinds: row.arrowKinds, post: post, comment: row.comment, helioData: helioData, hiddenReplyCount: hiddenReplyCount, collapseAutoModerator: collapseAutoModerator, commentSwipeActions: commentSwipeActions)
            .if(row.isRoot) { view in
              view.anchorPreference(key: CommentUtils.AnchorsKey.self, value: .center) { [row.comment.id: $0] }
            }
        }
      case let .more(parent):
        CommentLinkMore(arrowKinds: row.arrowKinds, comment: row.comment, post: post, postFullname: postFullname, parentElement: parent.map { .comment($0) } ?? .post($comments))
      case .continueThread:
        CommentLinkFull(post: post, arrowKinds: row.arrowKinds, comment: row.comment)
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
