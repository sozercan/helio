import Foundation
import SwiftUI

typealias Message = GenericRedditEntity<MessageData, AnyHashable>

extension Message {
  convenience init(data: T) {
    self.init(identity: data.identity, data: data)
  }

  func markReadIfNew(account: RedditCredential?) {
    guard data?.new == true else { return }
    Task { _ = await toggleRead(account: account) }
  }

  func toggleRead(account: RedditCredential?) async -> Bool {
    if let account, let fullname = data?.name {
      let old = data?.new ?? false
      await MainActor.run {
        withAnimation {
          data?.new = !old
        }
      }
      let result = await old ? RedditAPI.shared.readMessage(fullname, account: account) : RedditAPI.shared.unreadMessage(fullname, account: account)
      await MainActor.run {
        if result {
          RedditCredentialsManager.profile.adjustUnread(by: old ? -1 : 1, for: account.authorizationID)
        } else {
          withAnimation {
            data?.new = old
          }
        }
      }
      return result
    }
    return false
  }
}

struct MessageData: GenericRedditEntityDataType {
  let subreddit: String?
  let author_fullname: String?
  let id: String
  let subject: String?
  let author: String?
  let author_flair_text: String?
  let parent_id: String?
  let subreddit_name_prefixed: String?
  var new: Bool?
  let type: String?
  let body: RedditMarkdown?
  let link_title: String?
  let dest: String?
  let was_comment: Bool?
  let body_html: String?
  let name: String?
  let created: Double?
  let created_utc: Double?
  let context: String?
  var helioReadAllGeneration: Int?
  var helioFetchedAt: Date?

  var identity: ThingID {
    name.flatMap { ThingID(fullname: $0) } ?? ThingID(.message, id)
  }
}

extension MessageData {
  var commentDestination: Router.NavDest? {
    guard let subreddit, let context, let postID = getPostId(from: context) else { return nil }
    let post = Post(id: postID, subreddit: subreddit)
    let parent = parent_id.flatMap { ThingID(fullname: $0) }
    if let highlight = [parent, identity].compactMap(\.self).first(where: { $0.kind == .comment }) {
      return .reddit(.postHighlighted(post, highlight))
    }
    return .reddit(.post(post))
  }
}

func getPostId(from urlString: String) -> String? {
  let path = URLComponents(string: urlString)?.path ?? String(urlString.split(separator: "?").first ?? "")
  let parts = path.split(separator: "/").map(String.init)
  let comments: Int? = switch parts.first {
  case "r", "u", "user": parts.count > 2 && parts[2] == "comments" ? 2 : nil
  case "comments": 0
  default: nil
  }
  guard let comments, comments + 1 < parts.count else { return nil }
  return parts[comments + 1]
}
