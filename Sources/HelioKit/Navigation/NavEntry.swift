import SwiftUI

struct NavEntry: Hashable {
  let route: Route
  private let screen: Screen

  private final class Screen {
    var model: AnyObject?
    weak var stack: AnyObject?
    var state: ScreenState?

    init(model: AnyObject?) {
      self.model = model
    }
  }

  private init(_ route: Route, model: AnyObject?) {
    self.route = route
    screen = Screen(model: model)
  }

  init(_ route: Route) {
    self.init(route, model: nil)
  }

  static func post(_ post: Post, comment: ThingID? = nil) -> NavEntry {
    NavEntry(.post(PostRef(post, comment: comment)), model: post)
  }

  static func feed(_ subreddit: Subreddit) -> NavEntry {
    NavEntry(.feed(subreddit.feed), model: subreddit)
  }

  static func subredditInfo(_ subreddit: Subreddit) -> NavEntry {
    NavEntry(.subredditInfo(subreddit.feed), model: subreddit)
  }

  static func multi(_ multi: Multi) -> NavEntry {
    NavEntry(.multi(multi.identity), model: multi)
  }

  static func multiInfo(_ multi: Multi) -> NavEntry {
    NavEntry(.multiInfo(multi.identity), model: multi)
  }

  static func user(_ user: User) -> NavEntry {
    NavEntry(.user(user.identity), model: user)
  }

  static func setting(_ setting: Route.Setting) -> NavEntry {
    NavEntry(.setting(setting))
  }

  static func web(_ url: URL) -> NavEntry {
    NavEntry(.web(url))
  }

  static var friends: NavEntry {
    NavEntry(.friends)
  }

  static var modQueue: NavEntry {
    NavEntry(.modQueue)
  }

  static var recentlyRead: NavEntry {
    NavEntry(.recentlyRead)
  }

  static func == (lhs: NavEntry, rhs: NavEntry) -> Bool {
    lhs.route == rhs.route
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(route)
  }

  private func model<Model: AnyObject>(_ make: () -> Model) -> Model {
    if let model = screen.model as? Model {
      return model
    }
    let model = make()
    screen.model = model
    return model
  }

  func post(_ ref: PostRef) -> Post {
    model { Post(id: ref.id.bareID, subreddit: ref.subreddit?.name) }
  }

  func subreddit(_ feed: Feed) -> Subreddit {
    model { Subreddit(feed) }
  }

  func multi(_ path: MultiPath) -> Multi {
    model { Multi(identity: path) }
  }

  func user(_ name: Username) -> User {
    model { User(identity: name) }
  }

  func isSameScreen(as other: NavEntry) -> Bool {
    screen === other.screen
  }

  func keeping(_ shown: NavEntry) -> NavEntry {
    guard shown == self, shown.screen !== screen else { return self }
    if case let .feed(feed) = route {
      shown.takeSubredditDetails(from: self, feed: feed)
      return shown
    }
    if case let .post(ref) = route, shown.post(ref).data == nil, post(ref).data != nil {
      return self
    }
    return shown
  }

  private func takeSubredditDetails(from other: NavEntry, feed: Feed) {
    let mine = subreddit(feed), theirs = other.subreddit(feed)
    guard mine !== theirs, let data = theirs.data else { return }
    mine.data = mine.data.map { $0.takingAccountState(from: data) } ?? data
  }

  @MainActor
  func state(in stack: AnyObject) -> ScreenState {
    if screen.stack === stack, let state = screen.state {
      return state
    }
    let state = ScreenState()
    screen.stack = stack
    screen.state = state
    return state
  }
}

@MainActor
final class ScreenState {
  private var models: [ObjectIdentifier: AnyObject] = [:]
  private var shown: Set<ObjectIdentifier> = []

  nonisolated init() {}

  func keep<Model: AnyObject>(_ make: () -> Model) -> KeptModel<Model> {
    let id = ObjectIdentifier(Model.self)
    if let model = models[id] as? Model {
      return KeptModel(model, in: self)
    }
    let model = make()
    models[id] = model
    return KeptModel(model, in: self)
  }

  fileprivate func show(_ id: ObjectIdentifier) -> Bool {
    !shown.insert(id).inserted
  }
}

@MainActor
final class KeptModel<Model: AnyObject> {
  let model: Model
  private let state: ScreenState
  private var appeared = false

  fileprivate init(_ model: Model, in state: ScreenState) {
    self.model = model
    self.state = state
  }

  func takesOverOnAppear() -> Bool {
    guard !appeared else { return false }
    appeared = true
    return state.show(ObjectIdentifier(Model.self))
  }
}

struct NavPlace: Hashable, Sendable {
  let tab: Nav.TabIdentifier
  let column: Router.Column

  static func posts(_ column: Router.Column) -> NavPlace {
    NavPlace(tab: .posts, column: column)
  }

  static func tab(_ tab: Nav.TabIdentifier) -> NavPlace {
    NavPlace(tab: tab, column: .feed)
  }
}

extension EnvironmentValues {
  @Entry var navPlace = NavPlace.posts(.feed)
  @Entry var screenStack: AnyObject?
}
