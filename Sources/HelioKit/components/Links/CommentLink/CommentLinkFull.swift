import Defaults
import SwiftUI

struct CommentLinkFull: View {
  @Environment(\.nav) private var nav
  @Environment(\.navColumn) private var navColumn
  var post: Post
  var arrowKinds: [ArrowKind]
  var comment: Comment
  var indentLines: Int?
  @State private var loadMoreLoading = false
  @State private var id = UUID().uuidString
  @Environment(\.useTheme) private var selectedTheme

  var body: some View {
    let curveColor = selectedTheme.comments.theme.indentColor()
    let horPad = selectedTheme.comments.theme.innerPadding.horizontal
    let theme = selectedTheme.comments.theme
    let bars = !theme.indentColors.isEmpty
    if let data = comment.data {
      HStack {
        if !bars, data.depth != 0, indentLines != 0 {
          HStack(alignment: .bottom, spacing: 6) {
            let shapes = Array(1 ... Int(indentLines ?? data.depth ?? 1))
            ForEach(shapes, id: \.self) { i in
              if arrowKinds.indices.contains(i - 1) {
                let actualArrowKind = arrowKinds[i - 1]
                Arrows(kind: actualArrowKind)
              }
            }
          }
        }
        VStack {
          HStack {
            Image(systemName: "plus.message.fill")
            Text(loadMoreLoading ? "Just a sec..." : "View full conversation")
          }
          .allowsHitTesting(false)
          .padding(.vertical, 12)
        }
        .contentShape(Rectangle())
      }
      .padding(.horizontal, bars ? 0 : horPad)
      .frame(maxWidth: .infinity, alignment: .leading)
      .foregroundStyle(bars ? Color.accentColor : Color.primary)
      .commentDepthBar(bars ? data.depth ?? 0 : nil, theme: theme, top: 8, bottom: 8, separator: true)
      .background(bars ? theme.bg() : curveColor)
      .contentShape(Rectangle())
      .onTapGesture {
        if let parentID = data.parent_id.flatMap({ ThingID(fullname: $0) }), parentID.kind == .comment {
          nav.to(.reddit(.postHighlighted(post, parentID)), from: navColumn)
        } else {
          nav.to(.reddit(.post(post)), from: navColumn)
        }
      }
      .allowsHitTesting(!loadMoreLoading)
      .opacity(loadMoreLoading ? 0.5 : 1)
      .id("\(comment.id)-\(id)")
    } else {
      Text("Depressive load full :(")
    }
  }
}
