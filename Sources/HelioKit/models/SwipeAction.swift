import Foundation
import UIKit

struct SwipeActionsSet<Action: SwipeAction>: Codable, Hashable {
  let id: String
  var leftFirst: Action = .none
  var leftSecond: Action = .none
  var rightFirst: Action = .none
  var rightSecond: Action = .none

  var hasLeftActions: Bool {
    leftFirst != .none || leftSecond != .none
  }

  var hasRightActions: Bool {
    rightFirst != .none || rightSecond != .none
  }

  var hasAnyActions: Bool {
    hasLeftActions || hasRightActions
  }
}

protocol SwipeAction: RawRepresentable, CaseIterable, Codable, Hashable, Identifiable where RawValue == String, AllCases == [Self] {
  associatedtype Entity: AnyObject
  static var none: Self { get }
  var command: SwipeCommand<Entity> { get }
}

private enum SwipeKey: CodingKey { case base, id }

extension SwipeAction {
  var id: String {
    rawValue
  }

  init(from decoder: Decoder) throws {
    let base = try decoder.container(keyedBy: SwipeKey.self).nestedContainer(keyedBy: SwipeKey.self, forKey: .base)
    self = try Self(rawValue: base.decode(String.self, forKey: .id)) ?? .none
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: SwipeKey.self)
    let base = container.superEncoder(forKey: .base)
    var fields = base.container(keyedBy: SwipeKey.self)
    try fields.encode(id, forKey: .id)
    try command.style.encode(to: base)
  }
}

struct SwipeStyle: Encodable {
  struct Pair: Encodable {
    let normal: String
    let active: String

    init(_ normal: String, _ active: String? = nil) {
      self.normal = normal
      self.active = active ?? normal
    }
  }

  private enum CodingKeys: String, CodingKey { case label, icon, color, bgColor }

  let label: String
  let icon: Pair
  let color: Pair
  let bgColor: Pair
  let menuColor: String

  init(_ label: String, _ icon: String, _ activeIcon: String? = nil, color: String = "0B84FE", background: String? = nil, activeBackground: String? = nil) {
    self.label = label
    self.icon = Pair(icon, activeIcon)
    self.color = Pair(color)
    self.bgColor = Pair(background ?? "353439", activeBackground)
    self.menuColor = background ?? color
  }

  static let upvote = Self("Upvote", "arrow.up", "arrow.uturn.backward", color: "FFFFFF", background: "FEA00A", activeBackground: "FF463B")
  static let downvote = Self("Downvote", "arrow.down", "arrow.uturn.backward", color: "FFFFFF", background: "0B84FE", activeBackground: "FF463B")
  static let save = Self("Save", "bookmark.fill", "bookmark.slash.fill", color: "FFFFFF", background: "2FD058", activeBackground: "FF463B")
  static let reply = Self("Reply", "arrowshape.turn.up.left.fill")
}

struct SwipeContext {
  let account: ScreenAccount?
  let replies: ReplyModalInstance

  @MainActor
  func reply(_ target: ReplyModalInstance.Target) {
    replies.subject = .init(target: target, account: account)
  }
}

struct SwipeCommand<Entity> {
  let style: SwipeStyle
  let enabled: @MainActor (Entity, ScreenAccount?) -> Bool
  let active: @MainActor (Entity, ScreenAccount?) -> Bool
  let run: @MainActor (Entity, SwipeContext) async -> Void

  init(_ style: SwipeStyle, enabled: @escaping @MainActor (Entity, ScreenAccount?) -> Bool = { _, _ in true }, active: @escaping @MainActor (Entity, ScreenAccount?) -> Bool = { _, _ in false }, run: @escaping @MainActor (Entity, SwipeContext) async -> Void) {
    self.style = style
    self.enabled = enabled
    self.active = active
    self.run = run
  }

  static var none: Self {
    Self(.init("None", "circle.dashed", color: "7F7F80", background: "000000"), enabled: { _, _ in false }, run: { _, _ in })
  }
}

enum PostSwipe: String, SwipeAction {
  case upvote = "upvote-post-swipe-action"
  case downvote = "downvote-post-swipe-action"
  case save = "save-post-swipe-action"
  case seen = "seen-post-swipe-action"
  case filter = "filter-subreddit-swipe-action"
  case hide = "hide-post-swipe-action"
  case reply = "reply-post-swipe-action"
  case none

  var command: SwipeCommand<Post> {
    switch self {
    case .upvote: .init(.upvote, active: { item, _ in item.data?.likes == true }, run: { post, context in _ = await post.vote(.up, account: context.account?.credential) })
    case .downvote: .init(.downvote, active: { item, _ in item.data?.likes == false }, run: { post, context in _ = await post.vote(.down, account: context.account?.credential) })
    case .save: .init(.save, active: { item, _ in item.data?.saved == true }, run: { post, context in _ = await post.saveToggle(account: context.account?.credential) })
    case .seen: .init(.init("See/Unsee", "eye.fill", "eye.slash.fill"), active: { item, _ in item.data?.helioSeen == true }, run: { post, _ in
        await post.toggleSeen(optimistic: true)
      })
    case .filter: .init(.init("Filter Subreddit", "hand.raised.fill", "hand.raised.slash.fill"), active: { post, _ in
        post.data.map { UserCollectionsStore.shared.isSubredditFiltered($0.subreddit) } ?? false
      }, run: { post, _ in
        if let subreddit = post.data?.subreddit {
          await post.toggleFilterSubreddit(subreddit)
        }
      })
    case .hide: .init(.init("Hide", "eye.slash.fill", "eye.fill", color: "FFFFFF", background: "8E8E93"), active: { post, account in post.isHidden(for: account?.authorization) }, run: { post, context in
        _ = await post.toggleHidden(account: context.account?.credential)
      })
    case .reply: .init(.reply) { $1.reply(.post($0)) }
    case .none: .none
    }
  }
}

enum CommentSwipe: String, SwipeAction {
  case upvote = "upvote-comment-swipe-action"
  case downvote = "downvote-comment-swipe-action"
  case edit = "edit-comment-swipe-action"
  case reply = "reply-comment-swipe-action"
  case save = "save-comment-swipe-action"
  case selectText = "select-text-comment-swipe-action"
  case copy = "copy-comment-swipe-action"
  case delete = "delete-comment-swipe-action"
  case collapse = "collapse-comment-swipe-action"
  case none

  @MainActor private static func isAuthor(_ comment: Comment, _ account: ScreenAccount?) -> Bool {
    account?.user?.isNamed(comment.data?.author) == true
  }

  var command: SwipeCommand<Comment> {
    switch self {
    case .upvote: .init(.upvote, active: { item, _ in item.data?.likes == true }, run: { comment, context in _ = await comment.vote(action: .up, account: context.account?.credential) })
    case .downvote: .init(.downvote, active: { item, _ in item.data?.likes == false }, run: { comment, context in _ = await comment.vote(action: .down, account: context.account?.credential) })
    case .save: .init(.save, active: { item, _ in item.data?.saved == true }, run: { comment, context in _ = await comment.saveToggle(account: context.account?.credential) })
    case .edit: .init(.init("Edit comment", "pencil"), enabled: Self.isAuthor) { $1.reply(.commentEdit($0)) }
    case .reply: .init(.reply) { $1.reply(.comment($0)) }
    case .selectText: .init(.init("Select text", "selection.pin.in.out")) { comment, _ in
        comment.data?.helioSelecting = comment.data?.helioSelecting != true
      }
    case .copy: .init(.init("Copy text", "clipboard.fill")) { comment, _ in
        UIPasteboard.general.string = MarkdownUtil.plainText(comment.data?.body ?? "")
      }
    case .delete: .init(.init("Delete comment", "trash", color: "FFFFFF", background: "FF463B"), enabled: Self.isAuthor) { comment, context in
        _ = await comment.del(account: context.account?.credential)
      }
    case .collapse: .init(.init("Collapse comment", "eye.slash.fill", color: "FFFFFF", background: "FEA00A", activeBackground: "FF463B")) { comment, _ in
        comment.toggleCollapsed(optimistic: true)
      }
    case .none: .none
    }
  }
}

enum MessageSwipe: String, SwipeAction {
  case toggleRead = "toggle-read-message-swipe-action"
  case none

  var command: SwipeCommand<Message> {
    switch self {
    case .toggleRead: .init(.init("Read/Unread", "eye.fill", "eye.slash.fill", color: "FFFFFF", background: "0B84FE"), active: { item, _ in item.data?.new != true }, run: { message, context in
        _ = await message.toggleRead(account: context.account?.credential)
      })
    case .none: .none
    }
  }
}
