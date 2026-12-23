import Foundation
import SwiftUI

protocol GenericRedditEntityDataType: Codable, Hashable {
  associatedtype Identity: EntityIdentity
  var id: String { get }
  var identity: Identity { get }
}

@Observable
class GenericRedditEntity<T: GenericRedditEntityDataType, B: Hashable>: Identifiable, Hashable {
  let identity: T.Identity
  let id: String
  var data: T?
  var helioData: B?
  var loading = false
  var childrenHelio: [GenericRedditEntity<T, B>] = []
  var parentHelio: [GenericRedditEntity<T, B>]?

  init(identity: T.Identity, data: T? = nil) {
    self.identity = identity
    self.id = identity.rowID
    self.data = data
  }

  static func == (lhs: GenericRedditEntity<T, B>, rhs: GenericRedditEntity<T, B>) -> Bool {
    lhs === rhs || lhs.identity == rhs.identity
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(identity)
  }
}

extension GenericRedditEntity where T.Identity == ThingID {
  var fullname: String {
    identity.fullname
  }
}

enum RedditEntityType: Hashable, Equatable, Identifiable {
  case post(Post)
  case subreddit(Subreddit)
  case multi(Multi)
  case comment(Comment)
  case user(User)
  case message(Message)

  var id: String {
    switch self {
    case let .post(x): x.id
    case let .subreddit(x): x.id
    case let .multi(x): x.id
    case let .comment(x): x.fullname
    case let .user(x): x.id
    case let .message(x): x.fullname
    }
  }
}

extension RedditEntityType {
  static func rows(_ items: [Either<PostData, CommentData>], account: RedditCredential.AuthorizationID?, sub: Subreddit? = nil, layoutScope: PostLayoutScope? = nil, contentWidth: Double, fetchLinkMetadata: Bool? = nil) -> [RedditEntityType] {
    let datas = items.compactMap { item in
      if case let .first(post) = item { post } else { nil }
    }
    var posts = Post.initMultiple(datas: datas, account: account, sub: sub, layoutScope: layoutScope, contentWidth: contentWidth, fetchLinkMetadata: fetchLinkMetadata)[...]
    return items.compactMap { item in
      switch item {
      case .first: posts.popFirst().map { .post($0) }
      case let .second(comment): .comment(Comment(data: comment, account: account))
      }
    }
  }
}
