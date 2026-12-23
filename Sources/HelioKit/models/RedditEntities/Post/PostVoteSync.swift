import Foundation
import SwiftUI
import Synchronization

final class PostVoteSync: Sendable {
  static let shared = PostVoteSync()
  static let holdTime: TimeInterval = 300
  static let pruneThreshold = 2000

  struct Vote: Equatable {
    let sequence: Int
    let accountID: UUID?
    let likes: Bool?
    let castAt: Date
  }

  struct Fallback: Equatable {
    let likes: Bool?
  }

  private struct Entry {
    var base: Bool?
    var confirmed: Vote?
    var pending: [Vote] = []
  }

  private final class WeakPost: @unchecked Sendable {
    weak var post: Post?
    let accountID: UUID?

    init(_ post: Post, _ accountID: UUID?) {
      self.post = post
      self.accountID = accountID
    }
  }

  private struct VoteKey: Hashable {
    let accountID: UUID?
    let postID: String
  }

  private struct State {
    var votes: [VoteKey: Entry] = [:]
    var posts: [String: [WeakPost]] = [:]
    var pruneAt = PostVoteSync.pruneThreshold
    var nextSequence = 0
  }

  private let state = Mutex(State())
  private let now: @Sendable () -> Date

  init(now: @escaping @Sendable () -> Date = Date.init) {
    self.now = now
  }

  func reconciled(_ data: PostData, for accountID: UUID?) -> PostData {
    let key = VoteKey(accountID: accountID, postID: data.id)
    let now = now()
    let vote: Vote? = state.withLock { state in
      guard let entry = state.votes[key] else { return nil }
      if let pending = entry.pending.last {
        return pending
      }
      guard let confirmed = entry.confirmed, now.timeIntervalSince(confirmed.castAt) < Self.holdTime else {
        state.votes[key] = nil
        return nil
      }
      return confirmed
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

  func register(_ post: Post, for accountID: UUID?) {
    let id = post.id
    let ref = WeakPost(post, accountID)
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
  func record(_ likes: Bool?, for id: String, by accountID: UUID?, replacing previous: Bool? = nil) -> Vote {
    let castAt = now()
    return state.withLock { state in
      state.nextSequence += 1
      let vote = Vote(sequence: state.nextSequence, accountID: accountID, likes: likes, castAt: castAt)
      let key = VoteKey(accountID: accountID, postID: id)
      var entry = state.votes[key] ?? Entry()
      if entry.pending.isEmpty, entry.confirmed == nil {
        entry.base = previous
      }
      entry.pending.append(vote)
      state.votes[key] = entry
      return vote
    }
  }

  func confirm(_ vote: Vote, for id: String) {
    state.withLock { state in
      let key = VoteKey(accountID: vote.accountID, postID: id)
      guard var entry = state.votes[key], entry.pending.contains(vote) else { return }
      entry.pending.removeAll { $0.sequence <= vote.sequence }
      if entry.confirmed.map({ $0.sequence < vote.sequence }) ?? true {
        entry.confirmed = vote
      }
      state.votes[key] = entry
    }
  }

  func fail(_ vote: Vote, for id: String) -> Fallback? {
    let key = VoteKey(accountID: vote.accountID, postID: id)
    return state.withLock { state in
      guard var entry = state.votes[key], entry.pending.contains(vote) else { return nil }
      let wasShown = entry.pending.last == vote && entry.confirmed.map { $0.sequence < vote.sequence } ?? true
      entry.pending.removeAll { $0 == vote }
      let likes: Bool? = if let pending = entry.pending.last {
        pending.likes
      } else if let confirmed = entry.confirmed {
        confirmed.likes
      } else {
        entry.base
      }
      state.votes[key] = entry.pending.isEmpty && entry.confirmed == nil ? nil : entry
      return wasShown ? Fallback(likes: likes) : nil
    }
  }

  func shown(_ id: String, to accountID: UUID?) -> [Post] {
    let refs = state.withLock { state in state.posts[id] ?? [] }
    return refs.filter { $0.accountID == accountID }.compactMap(\.post)
  }
}

struct JoinsVoteSync: ViewModifier {
  let post: Post
  @Environment(\.screenAccount) private var account

  private struct Key: Hashable {
    let post: ObjectIdentifier
    let accountID: UUID?
  }

  func body(content: Content) -> some View {
    content.task(id: Key(post: ObjectIdentifier(post), accountID: account?.id)) { post.joinVoteSync(for: account?.id) }
  }
}
