import Foundation

struct RedditLink: Equatable {
  let url: URL
  let entity: RedditEntityType

  init?(_ target: RedditURLType) {
    guard let url = target.webURL else { return nil }
    self.url = url
    switch target {
    case let .post(id, _):
      entity = .post(Post(id: id, typePrefix: Post.prefix))
    case let .comment(id, _, _):
      entity = .comment(Comment(id: id, typePrefix: Comment.prefix))
    case let .subreddit(name):
      entity = .subreddit(Subreddit(id: name))
    case let .user(username):
      entity = .user(User(id: username, typePrefix: User.prefix))
    case .shareLink, .youtube, .other:
      return nil
    }
  }

  func load() {
    switch entity {
    case let .post(post): post.fetchItself()
    case let .comment(comment): comment.fetchItself()
    case let .user(user): user.fetchItself()
    case let .subreddit(sub): Task(priority: .utility) { await sub.loadIfNeeded() }
    case .multi, .message: break
    }
  }
}

extension RedditURLType {
  var webURL: URL? {
    switch self {
    case let .post(id, subreddit): URL(string: "https://reddit.com/r/\(subreddit)/comments/\(id)")
    case let .comment(id, postID, subreddit): URL(string: "https://reddit.com/r/\(subreddit)/comments/\(postID)/comment/\(id)")
    case let .subreddit(name): URL(string: "https://reddit.com/r/\(name)")
    case let .user(username): URL(string: "https://reddit.com/u/\(username)")
    case let .shareLink(url): url
    case .youtube, .other: nil
    }
  }
}
