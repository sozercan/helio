import Foundation
import SwiftUI

typealias Message = GenericRedditEntity<MessageData, AnyHashable>

extension Message {
  convenience init(data: T) {
    self.init(identity: data.identity, data: data)
  }

  @discardableResult
  func markReadIfNew(account: RedditCredential?, api: RedditAPI = .shared, profile: SelectedAccountProfile? = nil) -> Task<Void, Never>? {
    guard data?.new == true else { return nil }
    return Task { await setRead(true, account: account, api: api, profile: profile) }
  }

  func toggleRead(account: RedditCredential?) async {
    await setRead(data?.new == true, account: account)
  }

  private func setRead(_ read: Bool, account: RedditCredential?, api: RedditAPI = .shared, profile: SelectedAccountProfile? = nil) async {
    if let account, let fullname = data?.name {
      let changed = await MainActor.run {
        guard (data?.new ?? false) == read else { return false }
        withAnimation {
          data?.new = !read
        }
        return true
      }
      guard changed else { return }
      let result = await read ? api.readMessage(fullname, account: account) : api.unreadMessage(fullname, account: account)
      await MainActor.run {
        if result {
          (profile ?? RedditCredentialsManager.profile).adjustUnread(by: read ? -1 : 1, for: account.authorizationID)
        } else {
          withAnimation {
            data?.new = read
          }
        }
      }
    }
  }
}

struct MessageData: GenericRedditEntityDataType {
  let subreddit: String?
  let id: String
  let subject: String?
  let author: String?
  let parent_id: String?
  let subreddit_name_prefixed: String?
  var new: Bool?
  let type: String?
  let body: RedditMarkdown?
  let dest: String?
  let name: String?
  let created_utc: Double?
  let context: String?
  var helioReadAllGeneration: Int?
  var helioFetchedAt: Date?

  var identity: ThingID {
    name.flatMap { ThingID(fullname: $0) } ?? ThingID(.message, id)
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
