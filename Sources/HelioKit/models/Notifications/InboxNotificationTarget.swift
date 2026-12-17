import Foundation

enum InboxNotificationTarget: Equatable, Sendable {
  case comment(subreddit: String, postID: String, fullname: String)
  case message(String)

  init?(message: MessageData) {
    self.init(fullname: message.name, subreddit: message.subreddit, postID: message.context.flatMap(getPostId))
  }

  init?(fullname: String?, subreddit: String?, postID: String?) {
    guard let fullname else { return nil }
    if fullname.wholeMatch(of: /t4_[a-zA-Z0-9]+/) != nil {
      self = .message(fullname)
    } else if fullname.wholeMatch(of: /t1_[a-zA-Z0-9]+/) != nil,
              let subreddit, subreddit.wholeMatch(of: /[a-zA-Z0-9_-]+/) != nil,
              let postID, postID.wholeMatch(of: /[a-zA-Z0-9]+/) != nil
    {
      self = .comment(subreddit: subreddit, postID: postID, fullname: fullname)
    } else {
      return nil
    }
  }

  init?(userInfo: [AnyHashable: Any]) {
    self.init(fullname: userInfo["fullname"] as? String, subreddit: userInfo["subreddit"] as? String, postID: userInfo["postID"] as? String)
  }

  var userInfo: [String: String] {
    switch self {
    case let .comment(subreddit, postID, fullname):
      ["subreddit": subreddit, "postID": postID, "fullname": fullname]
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

  mutating func takeMessage(from messages: [MessageData]?, requestID: UUID, authorization: RedditCredential.AuthorizationID?) -> MessageData? {
    guard id == requestID, let message, let messages else { return nil }
    self.message = nil
    guard let authorization, self.authorization == authorization else { return nil }
    return messages.first { $0.name == message }
  }
}

@MainActor
extension Nav {
  func openInboxNotification(_ target: InboxNotificationTarget?, for authorization: RedditCredential.AuthorizationID) {
    self[.inbox].fullPath = []
    switch target {
    case let .comment(subreddit, postID, fullname):
      inboxRoute = InboxRoute()
      navigateTo(.inbox, .reddit(.postHighlighted(Post(id: postID, subID: subreddit), fullname)))
    case let .message(fullname):
      inboxRoute = InboxRoute(message: fullname, authorization: authorization)
      activeTab = .inbox
    case nil:
      inboxRoute = InboxRoute()
      activeTab = .inbox
    }
  }
}
