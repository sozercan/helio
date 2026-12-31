import Foundation
import HelioCore

struct RedditLink: Equatable {
  let url: URL
  let entity: RedditEntityType

  init?(_ target: RedditURLType) {
    guard let url = target.webURL else { return nil }
    self.url = url
    switch target {
    case let .post(id, subreddit):
      entity = .post(Post(id: id, subreddit: subreddit))
    case let .comment(id, _, _):
      entity = .comment(Comment(identity: ThingID(.comment, id)))
    case let .subreddit(name):
      entity = .subreddit(Subreddit(name: name))
    case let .user(username):
      entity = .user(User(name: username))
    case .shareLink, .youtube, .other:
      return nil
    }
  }

  func load() {
    switch entity {
    case let .post(post): post.fetchItself()
    case let .comment(comment): comment.fetchItself()
    case let .user(user): user.fetchItself()
    case let .subreddit(sub): Task(priority: .utility) { await sub.loadIfNeeded(account: ScreenAccount.selected?.credential) }
    case .multi, .message: break
    }
  }
}

extension RedditURLType {
  var webURL: URL? {
    switch self {
    case let .post(id, subreddit): Self.commentsURL(postID: id, subreddit: subreddit)
    case let .comment(id, postID, subreddit): Self.commentsURL(postID: postID, subreddit: subreddit)?.appending(path: "comment/\(id)")
    case let .subreddit(name): URL(string: "https://reddit.com/r/\(name)")
    case let .user(username): URL(string: "https://reddit.com/u/\(username)")
    case let .shareLink(url): url
    case .youtube, .other: nil
    }
  }

  private static func commentsURL(postID: String, subreddit: String?) -> URL? {
    let community = subreddit.map { "/r/\($0)" } ?? ""
    return URL(string: "https://reddit.com\(community)/comments/\(postID)")
  }
}
