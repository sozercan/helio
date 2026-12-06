import Alamofire
import Foundation

extension RedditAPI {
  enum ComposeResult: Equatable {
    case sent
    case rejected(String)
    case failed
  }

  func composeMessage(to recipient: String, subject: String, text: String, altCredential: RedditCredential? = nil) async -> ComposeResult {
    let params = ComposePayload(to: recipient, subject: subject, text: text)
    switch await self.doRequest("\(RedditAPI.redditApiURLBase)/api/compose", method: .post, params: params, decodable: RedditJSONResponse.self, altCredential: altCredential, attempt: Self.withoutTransientRetries) {
    case let .success(response):
      if let message = response.errorMessage {
        return .rejected(message)
      }
      return .sent
    case .failure:
      return .failed
    }
  }

  func replyToMessage(_ fullname: String, text: String, altCredential: RedditCredential? = nil) async -> ComposeResult {
    let params = NewReplyPayload(text: text, thing_id: fullname)
    switch await self.doRequest("\(RedditAPI.redditApiURLBase)/api/comment", method: .post, params: params, decodable: RedditJSONResponse.self, altCredential: altCredential, attempt: Self.withoutTransientRetries) {
    case let .success(response):
      if let message = response.errorMessage {
        return .rejected(message)
      }
      return .sent
    case .failure:
      return .failed
    }
  }

  struct ComposePayload: Codable {
    var api_type = "json"
    let to: String
    let subject: String
    let text: String
  }

  struct RedditJSONResponse: Decodable {
    struct Body: Decodable {
      let errors: [[String?]]?
    }

    let json: Body?

    init(json: Body?) {
      self.json = json
    }

    var errorMessage: String? {
      guard let first = json?.errors?.first, !first.isEmpty else { return nil }
      return first.count > 1 ? first[1] ?? first[0] : first[0]
    }
  }
}
