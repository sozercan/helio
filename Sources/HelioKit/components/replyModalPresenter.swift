import SwiftUI

struct ReplyModalPresenter: ViewModifier {
  @Environment(\.replyModal) private var replies

  func body(content: Content) -> some View {
    content.duoSheet(item: Bindable(replies).subject, content: composer)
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
