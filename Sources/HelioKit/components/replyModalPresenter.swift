import SwiftUI

struct ReplyModalPresenter: ViewModifier {
  @Environment(\.replyModal) private var replies
  @Environment(\.windowMetrics) private var metrics
  @State private var sheet: ReplyModalInstance.Subject?
  @State private var full: ReplyModalInstance.Subject?

  func body(content: Content) -> some View {
    content
      .onChange(of: replies.subject, initial: true) { _, subject in
        if subject == nil {
          full = nil
          sheet = nil
        } else if metrics.duoPosture != nil {
          full = subject
        } else {
          sheet = subject
        }
      }
      .sheet(item: $sheet, onDismiss: { replies.subject = nil }, content: composer)
      .fullScreenCover(item: $full, onDismiss: { replies.subject = nil }, content: composer)
  }

  @ViewBuilder
  private func composer(_ subject: ReplyModalInstance.Subject) -> some View {
    switch subject.target {
    case let .post(post): ReplyModalPost(post: post, account: subject.account)
    case let .comment(comment): ReplyModalComment(comment: comment, account: subject.account)
    case let .commentEdit(comment): EditReplyModalComment(comment: comment, account: subject.account)
    }
  }
}

extension View {
  func replyModalPresenter() -> some View {
    modifier(ReplyModalPresenter())
  }
}

@MainActor
@Observable
final class ReplyModalInstance {
  var subject: Subject?

  enum Target: Hashable {
    case post(Post)
    case comment(Comment)
    case commentEdit(Comment)
  }

  struct Subject: Hashable, Identifiable {
    let target: Target
    let account: ScreenAccount?

    var id: Self {
      self
    }
  }
}
