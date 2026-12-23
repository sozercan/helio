import Defaults
import SwiftUI

enum CommentBGSide {
  case top
  case middle
  case bottom
  case single
}

struct CommentBG: Shape {
  var cornerRadius: CGFloat = 10
  var pos: CommentBGSide
  func path(in rect: CGRect) -> Path {
    var roundingCorners: UIRectCorner = []

    switch pos {
    case .top:
      roundingCorners = [.topLeft, .topRight]
    case .middle:
      roundingCorners = []
    case .bottom:
      roundingCorners = [.bottomLeft, .bottomRight]
    case .single:
      roundingCorners = [.bottomLeft, .bottomRight, .topLeft, .topRight]
    }
    let path = UIBezierPath(roundedRect: rect, byRoundingCorners: roundingCorners, cornerRadii: CGSize(width: cornerRadius, height: cornerRadius))
    return Path(path.cgPath)
  }
}

struct CommentLink: View, Equatable {
  static func == (lhs: CommentLink, rhs: CommentLink) -> Bool {
    lhs.indentLines == rhs.indentLines && lhs.comment == rhs.comment && lhs.hasReplies == rhs.hasReplies
  }

  var indentLines: Int?
  var comment: Comment
  var commentHelioData: CommentHelioData
  var hasReplies = false

  var body: some View {
    CommentLinkContent(showReplies: false, arrowKinds: [], indentLines: indentLines, comment: comment, helioData: commentHelioData, hasReplies: hasReplies)
  }
}
