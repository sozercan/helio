import Foundation
import os

private let inboxLogger = Logger(subsystem: "com.sertacozercan.helio", category: "Inbox")

enum InboxFolder: String, CaseIterable, Identifiable, Hashable {
  case all = "inbox"
  case unread
  case messages
  case commentReplies = "comments"
  case postReplies = "selfreply"
  case mentions
  case sent

  var id: Self {
    self
  }

  var title: String {
    switch self {
    case .all: String(localized: "All")
    case .unread: String(localized: "Unread")
    case .messages: String(localized: "Messages")
    case .commentReplies: String(localized: "Comment Replies")
    case .postReplies: String(localized: "Post Replies")
    case .mentions: String(localized: "Mentions")
    case .sent: String(localized: "Sent")
    }
  }

  var systemImage: String {
    switch self {
    case .all: "tray"
    case .unread: "envelope.badge"
    case .messages: "envelope"
    case .commentReplies: "arrowshape.turn.up.left"
    case .postReplies: "text.bubble"
    case .mentions: "at"
    case .sent: "paperplane"
    }
  }

  var marksRead: Bool {
    self == .all || self == .unread
  }
}

extension RedditAPI {
  func fetchInbox(folder: InboxFolder = .all, after: String = "", limit: Int, markRead: Bool? = nil, account: RedditCredential) async -> PageResult<MessageData> {
    let params = FetchInboxPayload(mark: markRead ?? folder.marksRead ? "true" : "false", after: after, limit: limit)
    let result: PageResult<MessageData> = await fetchPage("\(RedditAPI.redditApiURLBase)/message/\(folder.rawValue).json", params: params, account: account)
    if case let .failure(error) = result {
      inboxLogger.error("Inbox fetch failed: \(error.logKind, privacy: .public)")
    }
    return result
  }

  struct FetchInboxPayload: Codable {
    var mark = "true"
    var count = 0
    var after = ""
    var before = ""
    var limit = 25
    var show = "all"
    var sr_detail = 1
    var raw_json = 1
  }
}
