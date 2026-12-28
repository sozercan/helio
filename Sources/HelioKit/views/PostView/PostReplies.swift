import Defaults
import SwiftUI

struct PostReplies: View {
  var commentsLoad: CommentsLoad
  var post: Post
  var subreddit: Subreddit
  var ignoreSpecificComment: Bool
  var highlightID: ThingID?
  var sort: CommentSortOption
  var proxy: ScrollViewProxy
  var commentSwipeActions: SwipeActionsSet<CommentSwipe>
  @Environment(\.useTheme) private var selectedTheme

  @Binding var topVisibleCommentId: String?
  @Binding var previousScrollTarget: String?
  var thread: CommentThread
  var session: PostSession
  var retry: () -> Void = {}

  var body: some View {
    let theme = selectedTheme.comments
    let horPad = theme.theme.outerHPadding
    let rows = CommentTree.rows(for: thread)
    let seenCommentIDs = session.seenCommentIDs
    Group {
      if commentsLoad.loaded, let failure = commentsLoad.failure, !rows.isEmpty {
        errorView(failure, minHeight: 80)
      }

      Group {
        ForEach(rows) { row in
          CommentTreeRowView(row: row, thread: thread, post: post, highlightID: ignoreSpecificComment ? nil : highlightID, unseen: row.isUnseen(in: seenCommentIDs), commentSwipeActions: commentSwipeActions)
            .equatable()
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: horPad, bottom: 0, trailing: horPad))
            .onAppear { session.rowShown(row.id) }
            .onDisappear { session.rowHidden(row.id) }
        }
        .transaction { transaction in
          transaction.animation = nil
        }
        Section {
          Spacer()
            .frame(height: 1)
            .listRowBackground(Color.clear)
            .id("on-change-spacer")
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
      }

      if !commentsLoad.loaded {
        ProgressView()
          .progressViewStyle(.circular)
          .frame(maxWidth: .infinity, minHeight: 100)
          .listRowBackground(Color.clear)
          .id("loading-comments")
      } else if let failure = commentsLoad.failure, rows.isEmpty {
        errorView(failure, minHeight: 200)
      } else if rows.isEmpty {
        Text(QuirkyMessageUtil.noCommentsFoundMessage())
          .frame(maxWidth: .infinity, minHeight: 300)
          .opacity(0.25)
          .listRowBackground(Color.clear)
          .multilineTextAlignment(.center)
          .id("no-comments-placeholder")
      }
    }
  }

  private func errorView(_ failure: RequestFailure, minHeight: CGFloat) -> some View {
    RequestFailureView(failure: failure, text: "Couldn't load comments", retryTitle: "Try again", retry: retry)
      .frame(maxWidth: .infinity, minHeight: minHeight)
      .listRowBackground(Color.clear)
      .id("comments-load-error")
  }
}
