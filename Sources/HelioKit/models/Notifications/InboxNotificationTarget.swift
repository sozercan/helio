import Foundation

enum InboxNotificationTarget: Equatable, Sendable {
  case comment(subreddit: String, postID: String, comment: ThingID)
  case message(String)

  init?(message: MessageData) {
    switch InboxItem(message) {
    case let .privateMessage(id): self.init(fullname: id.fullname, subreddit: nil, postID: nil)
    case let .comment(id, _, place): self.init(fullname: id.fullname, subreddit: place?.subreddit, postID: place?.postID)
    }
  }

  init?(fullname: String?, subreddit: String?, postID: String?) {
    guard let fullname else { return nil }
    if fullname.wholeMatch(of: /t4_[a-zA-Z0-9]+/) != nil {
      self = .message(fullname)
    } else if fullname.wholeMatch(of: /t1_[a-zA-Z0-9]+/) != nil, let comment = ThingID(fullname: fullname),
              let subreddit, subreddit.wholeMatch(of: /[a-zA-Z0-9_-]+/) != nil,
              let postID, postID.wholeMatch(of: /[a-zA-Z0-9]+/) != nil
    {
      self = .comment(subreddit: subreddit, postID: postID, comment: comment)
    } else {
      return nil
    }
  }

  init?(userInfo: [AnyHashable: Any]) {
    self.init(fullname: userInfo["fullname"] as? String, subreddit: userInfo["subreddit"] as? String, postID: userInfo["postID"] as? String)
  }

  var userInfo: [String: String] {
    switch self {
    case let .comment(subreddit, postID, comment):
      ["subreddit": subreddit, "postID": postID, "fullname": comment.fullname]
    case let .message(fullname):
      ["fullname": fullname]
    }
  }
}

struct InboxRoute {
  let id = UUID()
  var folder = InboxFolder.all
  var message: String?
  var authorization: RedditCredential.AuthorizationID?
  var pendingReply: MessageData?

  mutating func resolveMessage(from messages: [MessageData]?, requestID: UUID, authorization: RedditCredential.AuthorizationID?) {
    guard id == requestID, let message, let messages else { return }
    self.message = nil
    guard let authorization, self.authorization == authorization else { return }
    pendingReply = messages.first { $0.name == message }
  }
}

extension WindowState {
  var isInboxReplyBlocked: Bool {
    replies.subject != nil || commandTargets.isCoveredObservably(nav: nav)
  }

  func takePendingInboxReply(for authorization: RedditCredential.AuthorizationID?, composing: Bool) -> MessageData? {
    guard let reply = nav.inboxRoute.pendingReply else { return nil }
    guard nav.activeTab == .inbox, nav[.inbox].isAtRoot, let authorization, nav.inboxRoute.authorization == authorization else {
      nav.inboxRoute.pendingReply = nil
      return nil
    }
    guard !composing, !isInboxReplyBlocked else { return nil }
    nav.inboxRoute.pendingReply = nil
    return reply
  }
}

@MainActor
extension Nav {
  func openInboxNotification(_ target: InboxNotificationTarget?, for authorization: RedditCredential.AuthorizationID) {
    self[.inbox].fullPath = []
    switch target {
    case let .comment(subreddit, postID, comment):
      inboxRoute = InboxRoute()
      navigateTo(.inbox, .reddit(.postHighlighted(Post(id: postID, subreddit: subreddit), comment)))
    case let .message(fullname):
      inboxRoute = InboxRoute(message: fullname, authorization: authorization)
      activeTab = .inbox
    case nil:
      inboxRoute = InboxRoute()
      activeTab = .inbox
    }
  }
}
