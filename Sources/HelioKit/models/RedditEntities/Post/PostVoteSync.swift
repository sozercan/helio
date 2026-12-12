import Defaults
import Foundation
import Synchronization

final class PostVoteSync: Sendable {
  static let shared = PostVoteSync()
  static let holdTime: TimeInterval = 300

  struct Vote: Equatable {
    let accountID: UUID?
    let likes: Bool?
    let castAt: Date
  }

  private final class WeakPost: @unchecked Sendable {
    weak var post: Post?

    init(_ post: Post) {
      self.post = post
    }
  }

  private struct State {
    var votes: [String: Vote] = [:]
    var posts: [String: [WeakPost]] = [:]
  }

  private let state = Mutex(State())
  private let now: @Sendable () -> Date
  private let accountID: @Sendable () -> UUID?

  init(now: @escaping @Sendable () -> Date = Date.init, accountID: @escaping @Sendable () -> UUID? = { Defaults[.GeneralDefSettings].redditCredentialSelectedID }) {
    self.now = now
    self.accountID = accountID
  }

  func reconciled(_ data: PostData) -> PostData {
    let account = accountID()
    let now = now()
    let vote: Vote? = state.withLock { state in
      guard let vote = state.votes[data.id] else { return nil }
      guard now.timeIntervalSince(vote.castAt) < Self.holdTime else {
        state.votes[data.id] = nil
        return nil
      }
      return vote.accountID == account ? vote : nil
    }
    guard let vote else { return data }
    return Self.applying(vote.likes, to: data)
  }

  static func applying(_ likes: Bool?, to data: PostData) -> PostData {
    guard data.likes != likes else { return data }
    var data = data
    data.ups += weight(likes) - weight(data.likes)
    data.likes = likes
    return data
  }

  private static func weight(_ likes: Bool?) -> Int {
    switch likes {
    case true: 1
    case false: -1
    case nil: 0
    }
  }

  func register(_ post: Post) {
    let id = post.id
    let ref = WeakPost(post)
    state.withLock { state in
      var refs = state.posts[id, default: []].filter { $0.post != nil && $0.post !== post }
      refs.append(ref)
      state.posts[id] = refs
      if state.posts.count > 2000 {
        state.posts = state.posts.filter { $0.value.contains { $0.post != nil } }
      }
    }
  }

  @discardableResult
  func record(_ likes: Bool?, for id: String) -> Vote {
    let vote = Vote(accountID: accountID(), likes: likes, castAt: now())
    state.withLock { $0.votes[id] = vote }
    return vote
  }

  func forget(_ vote: Vote, for id: String) {
    state.withLock { state in
      if state.votes[id] == vote {
        state.votes[id] = nil
      }
    }
  }

  func copies(of id: String, except post: Post) -> [Post] {
    let refs = state.withLock { state in state.posts[id] ?? [] }
    return refs.compactMap(\.post).filter { $0 !== post }
  }
}
