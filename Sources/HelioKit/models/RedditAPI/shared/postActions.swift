import Alamofire
import Foundation

extension RedditAPI {
  struct ThingPayload: Encodable {
    let id: String
  }

  func setHidden(_ hidden: Bool, fullname: String, altCredential: RedditCredential? = nil) async -> Bool {
    switch await doRequest("\(RedditAPI.redditApiURLBase)/api/\(hidden ? "hide" : "unhide")", method: .post, params: ThingPayload(id: fullname), altCredential: altCredential) {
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

  func report(_ fullname: String, reason: String, subreddit: String?, altCredential: RedditCredential? = nil) async -> ComposeResult {
    let payload = ReportPayload(thing_id: fullname, reason: String(reason.prefix(100)), sr_name: subreddit)
    switch await doRequest("\(RedditAPI.redditApiURLBase)/api/report", method: .post, params: payload, decodable: RedditJSONResponse.self, altCredential: altCredential) {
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

  func blockUser(_ name: String, altCredential: RedditCredential? = nil) async -> Bool {
    switch await doRequest("\(RedditAPI.redditApiURLBase)/api/block_user", method: .post, params: BlockPayload(name: name), decodable: RedditJSONResponse.self, altCredential: altCredential) {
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

  func crosspost(_ fullname: String, to subreddit: String, title: String, nsfw: Bool, spoiler: Bool, altCredential: RedditCredential? = nil) async -> SubmitResult {
    let payload = CrosspostPayload(sr: subreddit, title: title.trimmingCharacters(in: .whitespacesAndNewlines), crosspost_fullname: fullname, nsfw: nsfw, spoiler: spoiler)
    switch await doRequest("\(RedditAPI.redditApiURLBase)/api/submit", method: .post, params: payload, decodable: SubmitResponse.self, altCredential: altCredential, attempt: Self.withoutTransientRetries) {
    case let .success(response):
      if let message = response.errorMessage {
        return .rejected(message)
      }
      return .posted(id: response.json?.data?.id, url: response.json?.data?.url.flatMap(URL.init(string:)))
    case .failure:
      return .failed
    }
  }
}
