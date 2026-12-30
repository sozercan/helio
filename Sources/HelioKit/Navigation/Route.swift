import Foundation

struct PostRef: Hashable, Sendable {
  let id: ThingID
  let subreddit: SubredditName?
  let comment: ThingID?

  init(_ id: ThingID, in subreddit: SubredditName?, comment: ThingID? = nil) {
    self.id = id
    self.subreddit = subreddit
    self.comment = comment
  }

  init(postID: String, subreddit: String?, comment: ThingID? = nil) {
    self.init(ThingID(.post, postID), in: subreddit.flatMap { SubredditName($0) }, comment: comment)
  }

  init(_ post: Post, comment: ThingID? = nil) {
    self.init(post.identity, in: post.data.flatMap { SubredditName($0.subreddit) } ?? post.subreddit.name, comment: comment)
  }

  static func == (lhs: PostRef, rhs: PostRef) -> Bool {
    lhs.id == rhs.id && lhs.comment == rhs.comment
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(id)
    hasher.combine(comment)
  }
}

extension PostRef: Codable {
  private enum CodingKeys: String, CodingKey {
    case postID, subreddit, comment
    case id
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let postID = try container.decodeIfPresent(String.self, forKey: .postID) ?? container.decode(String.self, forKey: .id)
    guard !postID.isEmpty else {
      throw DecodingError.dataCorruptedError(forKey: .postID, in: container, debugDescription: "Empty post id")
    }
    let comment = try container.decodeIfPresent(String.self, forKey: .comment).flatMap { ThingID(fullname: $0) }
    try self.init(postID: postID, subreddit: container.decodeIfPresent(String.self, forKey: .subreddit), comment: comment)
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id.bareID, forKey: .postID)
    try container.encodeIfPresent(subreddit?.name, forKey: .subreddit)
    try container.encodeIfPresent(comment?.fullname, forKey: .comment)
  }
}

enum Route: Hashable, Sendable {
  case feed(Feed)
  case subredditInfo(Feed)
  case multi(MultiPath)
  case multiInfo(MultiPath)
  case post(PostRef)
  case user(Username)
  case friends
  case modQueue
  case recentlyRead
  case setting(Setting)
  case web(URL)

  enum Setting: String, Codable, Sendable {
    case general, appearance, credentials, feeds, comments, media, gestures, filteredSubreddits, storage, help
    case themeGallery, webExtensions, about, faq, commentSwipe, postSwipe

    var parent: Self? {
      switch self {
      case .themeGallery: .appearance
      case .webExtensions: .general
      case .commentSwipe, .postSwipe: .gestures
      case .faq, .about: .help
      default: nil
      }
    }
  }

  var isFeed: Bool {
    switch self {
    case .feed, .multi: true
    default: false
    }
  }

  var opensInPostColumn: Bool {
    switch self {
    case .post, .web: true
    default: false
    }
  }

  var ownsDuoPanes: Bool {
    switch self {
    case .user, .subredditInfo, .multiInfo: true
    default: false
    }
  }

  var post: PostRef? {
    guard case let .post(ref) = self else { return nil }
    return ref
  }

  func isProfile(of userName: String?) -> Bool {
    guard case let .user(name) = self, let userName else { return false }
    return name == Username(userName)
  }
}

extension Route: Codable {
  private enum CodingKeys: String, CodingKey {
    case feed, subredditInfo, multi, multiInfo, post, user, screen, setting, web
    case subreddit
  }

  private enum Screen: String, Codable {
    case friends, modQueue, recentlyRead
  }

  private struct WindowSubreddit: Decodable {
    let _0: String
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    guard let key = container.allKeys.first else {
      throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "No route"))
    }
    func string() throws -> String {
      try container.decode(String.self, forKey: key)
    }
    func feed() throws -> Feed {
      guard let feed = try Feed(key: string()) else {
        throw DecodingError.dataCorruptedError(forKey: key, in: container, debugDescription: "Unknown feed")
      }
      return feed
    }
    switch key {
    case .feed: self = try .feed(feed())
    case .subredditInfo: self = try .subredditInfo(feed())
    case .multi: self = try .multi(MultiPath(string()))
    case .multiInfo: self = try .multiInfo(MultiPath(string()))
    case .post: self = try .post(container.decode(PostRef.self, forKey: .post))
    case .user: self = try .user(Username(string()))
    case .setting: self = try .setting(container.decode(Setting.self, forKey: .setting))
    case .web: self = try .web(container.decode(URL.self, forKey: .web))
    case .screen:
      self = switch try container.decode(Screen.self, forKey: .screen) {
      case .friends: .friends
      case .modQueue: .modQueue
      case .recentlyRead: .recentlyRead
      }
    case .subreddit:
      self = try .feed(Feed(named: container.decode(WindowSubreddit.self, forKey: .subreddit)._0))
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case let .feed(feed): try container.encode(feed.spelledKey, forKey: .feed)
    case let .subredditInfo(feed): try container.encode(feed.spelledKey, forKey: .subredditInfo)
    case let .multi(path): try container.encode(path.path, forKey: .multi)
    case let .multiInfo(path): try container.encode(path.path, forKey: .multiInfo)
    case let .post(ref): try container.encode(ref, forKey: .post)
    case let .user(user): try container.encode(user.name, forKey: .user)
    case .friends: try container.encode(Screen.friends, forKey: .screen)
    case .modQueue: try container.encode(Screen.modQueue, forKey: .screen)
    case .recentlyRead: try container.encode(Screen.recentlyRead, forKey: .screen)
    case let .setting(setting): try container.encode(setting, forKey: .setting)
    case let .web(url): try container.encode(url, forKey: .web)
    }
  }
}

private extension Feed {
  var spelledKey: String {
    name.map { Self.subredditPrefix + $0.name } ?? key
  }
}
