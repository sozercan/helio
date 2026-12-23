import Alamofire
import Foundation

extension RedditAPI {
  struct ThingPayload: Encodable {
    let id: String
  }

  func setHidden(_ hidden: Bool, fullname: String, account: RedditCredential) async -> Bool {
    switch await doRequest("\(RedditAPI.redditApiURLBase)/api/\(hidden ? "hide" : "unhide")", method: .post, params: ThingPayload(id: fullname), account: account) {
    case .success: true
    case .failure: false
    }
  }

  struct ReportPayload: Encodable {
    var api_type = "json"
    let thing_id: String
    let reason: String
    let sr_name: String?
  }

  func report(_ fullname: String, reason: String, subreddit: String?, account: RedditCredential) async -> ComposeResult {
    let payload = ReportPayload(thing_id: fullname, reason: String(reason.prefix(100)), sr_name: subreddit)
    switch await doRequest("\(RedditAPI.redditApiURLBase)/api/report", method: .post, params: payload, decodable: RedditJSONResponse.self, account: account) {
    case let .success(response):
      if let message = response.errorMessage {
        return .rejected(message)
      }
      return .sent
    case .failure:
      return .failed
    }
  }

  struct BlockPayload: Encodable {
    var api_type = "json"
    let name: String
  }

  func blockUser(_ name: String, account: RedditCredential) async -> Bool {
    switch await doRequest("\(RedditAPI.redditApiURLBase)/api/block_user", method: .post, params: BlockPayload(name: name), decodable: RedditJSONResponse.self, account: account) {
    case let .success(response): response.errorMessage == nil
    case .failure: false
    }
  }

  struct CrosspostPayload: Encodable {
    var api_type = "json"
    var kind = "crosspost"
    let sr: String
    let title: String
    let crosspost_fullname: String
    let nsfw: Bool
    let spoiler: Bool
    var sendreplies = true
    var resubmit = true
  }

  struct Crosspost {
    let fullname: String
    let subreddit: String
    let title: String
    var nsfw = false
    var spoiler = false
  }

  func crosspost(_ crosspost: Crosspost, account: RedditCredential) async -> SubmitResult {
    let payload = CrosspostPayload(sr: crosspost.subreddit, title: crosspost.title.trimmingCharacters(in: .whitespacesAndNewlines), crosspost_fullname: crosspost.fullname, nsfw: crosspost.nsfw, spoiler: crosspost.spoiler)
    switch await doRequest("\(RedditAPI.redditApiURLBase)/api/submit", method: .post, params: payload, decodable: SubmitResponse.self, account: account, attempt: Self.withoutTransientRetries) {
    case let .success(response):
      if let message = response.errorMessage {
        return .rejected(message)
      }
      return Self.postedResult(id: response.json?.data?.id, url: response.json?.data?.url)
    case .failure:
      return .failed
    }
  }
}
