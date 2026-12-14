import SwiftUI

struct ReplyModalPresenter: ViewModifier {
  @Environment(\.replyModal) private var replies

  func body(content: Content) -> some View {
    content.sheet(item: Bindable(replies).subject) { subject in
      switch subject {
      case let .post(post): ReplyModalPost(post: post)
      case let .comment(comment): ReplyModalComment(comment: comment)
      case let .commentEdit(comment): EditReplyModalComment(comment: comment)
      }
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

  enum Subject: Hashable, Identifiable {
    case post(Post)
    case comment(Comment)
    case commentEdit(Comment)

    var id: Self {
      self
    }
  }
}
