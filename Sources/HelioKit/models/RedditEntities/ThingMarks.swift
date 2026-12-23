import Foundation
import SwiftUI
import Synchronization

protocol MarkableData: GenericRedditEntityDataType where Identity == ThingID {
  var likes: Bool? { get set }
  var voteTotal: Int { get set }
  var isSaved: Bool { get set }
}

extension MarkableData {
  mutating func vote(_ likes: Bool?) {
    guard likes != self.likes else { return }
    voteTotal += Self.weight(likes) - Self.weight(self.likes)
    self.likes = likes
  }

  private static func weight(_ likes: Bool?) -> Int {
    switch likes {
    case true: 1
    case false: -1
    case nil: 0
    }
  }
}

protocol MarkableEntity: AnyObject {
  var thing: ThingID { get }
  var likes: Bool? { get }
  var isSaved: Bool { get }
  func show(likes: Bool?)
  func show(saved: Bool)
  @MainActor func catchUp(with marks: ThingMarks, for account: ThingMarks.Account?)
}

struct ReadMark: Equatable, Sendable {
  var commentCount: Int
  var commentIDs: String?
}

@Observable
final class ThingMarks: @unchecked Sendable {
  typealias Account = RedditCredential.AuthorizationID

  static let shared = ThingMarks()
  static let holdTime: TimeInterval = 300
  static let pruneThreshold = 2000

  struct Change<Value: Sendable>: Sendable {
    let sequence: Int
    let value: Value
    let madeAt: Date
  }

  struct History<Value: Sendable> {
    let base: Value
    var confirmed: Change<Value>?
    var pending: [Change<Value>] = []

    var shown: Value {
      (pending.last ?? confirmed).map(\.value) ?? base
    }

    func held(at now: Date) -> Change<Value>? {
      pending.last ?? confirmed.flatMap { now.timeIntervalSince($0.madeAt) < ThingMarks.holdTime ? $0 : nil }
    }
  }

  struct Marks {
    var likes: History<Bool?>?
    var saved: History<Bool>?
  }

  struct Mark<Value: Sendable> {
    let history: WritableKeyPath<Marks, History<Value>?>
    let current: (any MarkableEntity) -> Value
    let show: (any MarkableEntity, Value) -> Void
  }

  private struct Shown {
    weak var entity: (any MarkableEntity)?
    let account: Account?
  }

  private struct State {
    var marks: [Account: [ThingID: Marks]] = [:]
    var hidden: [Account: [ThingID: Bool]] = [:]
    var hiding: [Account: Set<ThingID>] = [:]
    var reads: [String: ReadMark] = [:]
    var loadedReads: Set<String> = []
    var changedReads: Set<String> = []
    var joining: [Shown] = []
    var shown: [ThingID: [Shown]] = [:]
    var pruneAt = ThingMarks.pruneThreshold
    var nextSequence = 0
  }

  @ObservationIgnored private let state = Mutex(State())
  @ObservationIgnored private let store: SeenPostStore
  @ObservationIgnored private let now: @Sendable () -> Date
  private var hiddenVersion = 0

  init(store: SeenPostStore = SeenPostStore(), now: @escaping @Sendable () -> Date = Date.init) {
    self.store = store
    self.now = now
  }

  func join(_ entity: any MarkableEntity, for account: Account?) {
    if Thread.isMainThread {
      MainActor.assumeIsolated { register([Shown(entity: entity, account: account)]) }
      return
    }
    let isFirst = state.withLock { state in
      state.joining.append(Shown(entity: entity, account: account))
      return state.joining.count == 1
    }
    guard isFirst else { return }
    Task { @MainActor in
      register(state.withLock { state in
        defer { state.joining = [] }
        return state.joining
      })
    }
  }

  @MainActor
  private func register(_ joining: [Shown]) {
    let changed = state.withLock { state in
      joining.filter { joined in
        guard let entity = joined.entity else { return false }
        let thing = entity.thing
        state.shown[thing] = state.shown[thing, default: []].filter { $0.entity != nil && $0.entity !== entity } + [joined]
        return joined.account.flatMap { state.marks[$0]?[thing] } != nil || state.changedReads.contains(thing.bareID)
      }
    }
    for joined in changed {
      joined.entity?.catchUp(with: self, for: joined.account)
    }
    state.withLock { state in
      guard state.shown.count > state.pruneAt else { return }
      state.shown = state.shown.filter { $0.value.contains { $0.entity != nil } }
      state.pruneAt = max(Self.pruneThreshold, state.shown.count * 2)
    }
  }

  func shown(_ thing: ThingID, to account: Account?) -> [any MarkableEntity] {
    state.withLock { $0.shown[thing] ?? [] }.filter { $0.account == account }.compactMap(\.entity)
  }

  @MainActor
  func forget(_ credentialID: UUID) {
    state.withLock { state in
      state.marks = state.marks.filter { $0.key.credentialID != credentialID }
      state.hidden = state.hidden.filter { $0.key.credentialID != credentialID }
    }
    hiddenVersion += 1
  }
}

extension ThingMarks {
  func reconciled<Data: MarkableData>(_ data: Data, for account: Account?) -> Data {
    guard let account, let marks = state.withLock({ $0.marks[account]?[data.identity] }) else { return data }
    let now = now()
    var data = data
    if let vote = marks.likes?.held(at: now) {
      data.vote(vote.value)
    }
    if let save = marks.saved?.held(at: now) {
      data.isSaved = save.value
    }
    return data
  }

  func record<Value>(_ mark: Mark<Value>, _ value: Value, replacing previous: Value, for thing: ThingID, by account: Account) -> Change<Value> {
    let now = now()
    return state.withLock { state in
      state.nextSequence += 1
      let change = Change(sequence: state.nextSequence, value: value, madeAt: now)
      var marks = state.marks[account]?[thing] ?? Marks()
      var history = marks[keyPath: mark.history].flatMap { $0.held(at: now) == nil ? nil : $0 } ?? History(base: previous)
      history.pending.append(change)
      marks[keyPath: mark.history] = history
      state.marks[account, default: [:]][thing] = marks
      return change
    }
  }

  func confirm<Value>(_ mark: Mark<Value>, _ change: Change<Value>, for thing: ThingID, by account: Account) {
    state.withLock { state in
      guard var history = state.marks[account]?[thing]?[keyPath: mark.history], history.pending.contains(where: { $0.sequence == change.sequence }) else { return }
      history.pending.removeAll { $0.sequence <= change.sequence }
      history.confirmed = change
      state.marks[account]?[thing]?[keyPath: mark.history] = history
    }
  }

  func fail<Value>(_ mark: Mark<Value>, _ change: Change<Value>, for thing: ThingID, by account: Account) -> Value? {
    state.withLock { state in
      guard var history = state.marks[account]?[thing]?[keyPath: mark.history], history.pending.contains(where: { $0.sequence == change.sequence }) else { return nil }
      history.pending.removeAll { $0.sequence == change.sequence }
      state.marks[account]?[thing]?[keyPath: mark.history] = history.pending.isEmpty && history.confirmed == nil ? nil : history
      return history.shown
    }
  }

  @MainActor
  private func show<Value>(_ mark: Mark<Value>, _ value: Value, on thing: ThingID, to account: Account) {
    withAnimation(.spring()) {
      shown(thing, to: account).forEach { mark.show($0, value) }
    }
  }

  func change<Value>(_ mark: Mark<Value>, of entity: any MarkableEntity, to value: Value, by account: Account, send: () async -> Bool) async -> Bool {
    let thing = entity.thing
    let change = await MainActor.run {
      join(entity, for: account)
      let change = record(mark, value, replacing: mark.current(entity), for: thing, by: account)
      show(mark, value, on: thing, to: account)
      return change
    }
    guard await send() else {
      await MainActor.run {
        if let value = fail(mark, change, for: thing, by: account) {
          show(mark, value, on: thing, to: account)
        }
      }
      return false
    }
    confirm(mark, change, for: thing, by: account)
    return true
  }
}

extension ThingMarks.Mark where Value == Bool? {
  static var likes: Self {
    Self(history: \.likes, current: { $0.likes }, show: { $0.show(likes: $1) })
  }
}

extension ThingMarks.Mark where Value == Bool {
  static var saved: Self {
    Self(history: \.saved, current: { $0.isSaved }, show: { $0.show(saved: $1) })
  }
}

extension ThingMarks {
  func hidden(for account: Account?) -> [ThingID: Bool] {
    access(keyPath: \.hiddenVersion)
    guard let account else { return [:] }
    return state.withLock { $0.hidden[account] ?? [:] }
  }

  @MainActor
  func setHidden(_ hidden: Bool, _ thing: ThingID, for account: Account) {
    state.withLock { $0.hidden[account, default: [:]][thing] = hidden }
    hiddenVersion += 1
  }

  func beginHiding(_ thing: ThingID, for account: Account) -> Bool {
    state.withLock { $0.hiding[account, default: []].insert(thing).inserted }
  }

  func endHiding(_ thing: ThingID, for account: Account) {
    state.withLock { _ = $0.hiding[account]?.remove(thing) }
  }
}

extension ThingMarks {
  func loadReads(of posts: [PostData]) {
    loadReads(of: posts.flatMap { [$0.id] + ($0.crosspostOriginal.map { [$0.id] } ?? []) })
  }

  private func loadReads(of ids: [String]) {
    let stored = store.load(ids)
    state.withLock { state in
      for id in ids where !state.changedReads.contains(id) {
        state.reads[id] = stored[id]
        state.loadedReads.insert(id)
      }
    }
  }

  func read(_ postID: String) -> ReadMark? {
    if !state.withLock({ $0.loadedReads.contains(postID) }) {
      loadReads(of: [postID])
    }
    return state.withLock { $0.reads[postID] }
  }

  func updateRead(_ postID: String, _ change: (inout ReadMark?) -> Void) {
    _ = read(postID)
    state.withLock { state in
      var mark = state.reads[postID]
      change(&mark)
      guard mark != state.reads[postID] else { return }
      state.reads[postID] = mark
      state.changedReads.insert(postID)
      store.save(postID) { [weak self] in
        self?.state.withLock { $0.changedReads.contains(postID) ? .some($0.reads[postID]) : nil }
      }
    }
  }

  @MainActor
  func showRead(_ postID: String) {
    let mark = read(postID)
    for post in state.withLock({ $0.shown[ThingID(.post, postID)] ?? [] }).compactMap({ $0.entity as? Post }) where post.helioData?.read != mark {
      post.helioData?.read = mark
    }
  }

  @MainActor
  func forgetReads() {
    let ids = state.withLock { state in
      let ids = Array(state.reads.keys)
      state.reads = [:]
      state.changedReads = []
      return ids
    }
    ids.forEach(showRead)
  }
}

extension GenericRedditEntity: MarkableEntity where T: MarkableData {
  var thing: ThingID {
    identity
  }

  var likes: Bool? {
    data?.likes
  }

  var isSaved: Bool {
    data?.isSaved ?? false
  }

  func show(likes: Bool?) {
    guard var data, data.likes != likes else { return }
    data.vote(likes)
    self.data = data
  }

  func show(saved: Bool) {
    guard data?.isSaved != saved else { return }
    data?.isSaved = saved
  }

  func catchUp(with marks: ThingMarks, for account: ThingMarks.Account?) {
    if let data {
      let latest = marks.reconciled(data, for: account)
      if latest.likes != data.likes || latest.isSaved != data.isSaved {
        self.data = latest
      }
    }
    if identity.kind == .post {
      marks.showRead(identity.bareID)
    }
  }

  func vote(_ action: RedditAPI.VoteAction, account: RedditCredential?) async -> Bool {
    guard let account, let authorization = account.authorizationID else { return false }
    let vote: RedditAPI.VoteAction = action.boolVersion() == likes ? .none : action
    return await ThingMarks.shared.change(.likes, of: self, to: vote.boolVersion(), by: authorization) {
      await RedditAPI.shared.vote(vote, id: thing.fullname, account: account)
    }
  }

  func saveToggle(account: RedditCredential?) async -> Bool {
    guard let account, let authorization = account.authorizationID, data != nil else { return false }
    let saved = isSaved
    return await ThingMarks.shared.change(.saved, of: self, to: !saved, by: authorization) {
      await RedditAPI.shared.save(!saved, id: thing.fullname, account: account)
    }
  }
}
