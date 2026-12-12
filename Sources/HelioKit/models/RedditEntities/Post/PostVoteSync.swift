import Defaults
import Foundation
import Synchronization

final class PostVoteSync: Sendable {
  static let shared = PostVoteSync()
  static let holdTime: TimeInterval = 300
  static let pruneThreshold = 2000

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

  private struct VoteKey: Hashable {
    let accountID: UUID?
    let postID: String
  }

  private struct State {
    var votes: [VoteKey: Vote] = [:]
    var posts: [String: [WeakPost]] = [:]
    var pruneAt = PostVoteSync.pruneThreshold
  }

  private let state = Mutex(State())
  private let now: @Sendable () -> Date
  private let accountID: @Sendable () -> UUID?

  init(now: @escaping @Sendable () -> Date = Date.init, accountID: @escaping @Sendable () -> UUID? = { Defaults[.GeneralDefSettings].redditCredentialSelectedID }) {
    self.now = now
    self.accountID = accountID
  }

  func reconciled(_ data: PostData) -> PostData {
    let key = VoteKey(accountID: accountID(), postID: data.id)
    let now = now()
    let vote: Vote? = state.withLock { state in
      guard let vote = state.votes[key] else { return nil }
      guard now.timeIntervalSince(vote.castAt) < Self.holdTime else {
        state.votes[key] = nil
        return nil
      }
      return vote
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
      if state.posts.count > state.pruneAt {
        state.posts = state.posts.filter { $0.value.contains { $0.post != nil } }
        state.pruneAt = max(Self.pruneThreshold, state.posts.count * 2)
      }
    }
  }

  @discardableResult
  func record(_ likes: Bool?, for id: String) -> Vote {
    let vote = Vote(accountID: accountID(), likes: likes, castAt: now())
    state.withLock { $0.votes[VoteKey(accountID: vote.accountID, postID: id)] = vote }
    return vote
  }

  @discardableResult
  func forget(_ vote: Vote, for id: String) -> Bool {
    let key = VoteKey(accountID: vote.accountID, postID: id)
    let removed = state.withLock { state in
      guard state.votes[key] == vote else { return false }
      state.votes[key] = nil
      return true
    }
    return removed && vote.accountID == accountID()
  }

  func copies(of id: String, except post: Post) -> [Post] {
    let refs = state.withLock { state in state.posts[id] ?? [] }
    return refs.compactMap(\.post).filter { $0 !== post }
  }
}
