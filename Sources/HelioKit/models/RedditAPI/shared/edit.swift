import Alamofire
import Foundation

extension RedditAPI {
  func edit(fullname: String, newText: String, altCredential: RedditCredential? = nil) async -> CommentWriteResult {
    let params = EditUserTextPayload(text: newText, thing_id: fullname)
    switch await self.doRequest(
      "\(RedditAPI.redditApiURLBase)/api/editusertext?raw_json=1",
      method: .post,
      params: params,
      decodable: CommentWriteResponse.self,
      altCredential: altCredential,
      attempt: Self.withoutTransientRetries,
    ) {
    case let .success(response):
      if let message = response.errorMessage {
        return .rejected(message)
      }
      return .submitted(response.comment)
    case .failure:
      return .failed
    }
  }

  struct EditUserTextPayload: Codable {
    var api_type = "json"
    var text: String
    var thing_id: String
  }
}
