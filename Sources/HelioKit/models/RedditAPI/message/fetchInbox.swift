import Alamofire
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
  func fetchInbox(folder: InboxFolder = .all, after: String = "", limit: Int, markRead: Bool? = nil, altCredential: RedditCredential? = nil) async -> ([MessageData]?, String?)? {
    let params = FetchInboxPayload(mark: markRead ?? folder.marksRead ? "true" : "false", after: after, limit: limit)
    switch await self.doRequest("\(RedditAPI.redditApiURLBase)/message/\(folder.rawValue).json", method: .get, params: params, paramsLocation: .queryString, decodable: Listing<MessageData>.self, altCredential: altCredential) {
    case let .success(data):
      return (data.data?.children?.map(\.data).compactMap(\.self), data.data?.after)
    case let .failure(error):
      inboxLogger.error("Inbox fetch failed: \(error.localizedDescription)")
      return nil
    }
  }

  struct InboxPage {
    let messages: [MessageData]
    let after: String?
    let skipped: Int
  }

  func fetchUnreadPage(after: String = "", limit: Int, altCredential: RedditCredential? = nil) async -> InboxPage? {
    let params = FetchInboxPayload(mark: "false", after: after, limit: limit)
    switch await self.doRequest("\(RedditAPI.redditApiURLBase)/message/unread.json", method: .get, params: params, paramsLocation: .queryString, decodable: Listing<MessageData>.self, altCredential: altCredential) {
    case let .success(data):
      guard let listing = data.data, let children = listing.children else { return nil }
      let messages = children.compactMap(\.data)
      return InboxPage(messages: messages, after: listing.after, skipped: listing.skippedChildren + children.count - messages.count)
    case let .failure(error):
      inboxLogger.error("Unread fetch failed: \(error.localizedDescription)")
      return nil
    }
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
