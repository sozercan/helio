import Defaults
import SwiftUI

struct CommentLinkMore: View {
  var arrowKinds: [ArrowKind]
  var more: MoreComments
  var thread: CommentThread
  var post: Post
  @State var loadMoreLoading = false

  @Environment(\.useTheme) private var selectedTheme
  @Environment(\.commentSort) private var sort
  @Environment(\.screenAccount) private var account

  var body: some View {
    let theme = selectedTheme.comments
    let horPad = selectedTheme.comments.theme.innerPadding.horizontal
    let bars = !theme.theme.indentColors.isEmpty
    let count = more.count
    if count > 0 || !more.children.isEmpty {
      HStack(spacing: 0) {
        if !bars, more.depth != 0 {
          HStack(alignment: .bottom, spacing: 6) {
            let shapes = Array(1 ... more.depth)
            ForEach(shapes, id: \.self) { i in
              if arrowKinds.indices.contains(i - 1) {
                let actualArrowKind = arrowKinds[i - 1]
                Arrows(kind: actualArrowKind, offset: theme.theme.innerPadding.vertical + theme.theme.repliesSpacing)
              }
            }
          }
        }
        HStack {
          Image(systemName: "plus.message.fill")
          HStack(spacing: 3) {
            HStack(spacing: 0) {
              Text("Load")
              if loadMoreLoading {
                Text("ing")
                  .transition(.scale.combined(with: .opacity))
              }
            }
            Text(count == 0 ? "some" : String(count))
            HStack(spacing: 0) {
              Text("more")
              if loadMoreLoading {
                Text("...")
                  .transition(.scale.combined(with: .opacity))
              }
            }
          }
        }
        .padding(.vertical, selectedTheme.comments.theme.loadMoreInnerPadding.vertical)
        .padding(.horizontal, selectedTheme.comments.theme.loadMoreInnerPadding.horizontal)
        .opacity(loadMoreLoading ? 0.5 : 1)
        .mask(Capsule(style: .continuous).fill(.black))
        .background(Capsule(style: .continuous).fill(selectedTheme.comments.theme.loadMoreBackground()))
        .padding(.top, more.depth == 0 ? 0 : theme.theme.repliesSpacing)
        .padding(.vertical, max(0, theme.theme.innerPadding.vertical - (more.depth == 0 ? theme.theme.cornerRadius : 0)))
        .compositingGroup()
        .contentFont(selectedTheme.comments.theme.loadMoreText.size, selectedTheme.comments.theme.loadMoreText.weight.t, relativeTo: .detail)
        .foregroundColor(selectedTheme.comments.theme.loadMoreText.color())
      }
      .padding(.horizontal, bars ? 0 : horPad)
      .frame(maxWidth: .infinity, alignment: .leading)
      .commentDepthBar(bars ? more.depth : nil, theme: theme.theme, top: 8, bottom: 8, separator: true)
      .background(selectedTheme.comments.theme.bg())
      .contentShape(Rectangle())
      .onTapGesture { loadMore() }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(loadMoreLoading ? "Loading more replies" : count == 0 ? "Load more replies" : "Load \(count) more replies")
      .accessibilityAddTraits(.isButton)
      .accessibilityAction { loadMore() }
      .allowsHitTesting(!loadMoreLoading)
      .id("\(more.rowID)-more")
    }
  }

  private func loadMore() {
    guard !loadMoreLoading else { return }
    withAnimation(spring) {
      loadMoreLoading = true
    }
    Task(priority: .userInitiated) {
      await thread.load(more, of: post, avatarSize: selectedTheme.comments.theme.badge.avatar.size, sort: sort, account: account?.credential)
      await MainActor.run {
        doThisAfter(0.5) {
          withAnimation(spring) {
            loadMoreLoading = false
          }
        }
      }
    }
  }
}
