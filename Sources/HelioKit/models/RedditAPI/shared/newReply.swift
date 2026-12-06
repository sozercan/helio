import Alamofire
import Foundation

extension RedditAPI {
  enum CommentWriteResult: Equatable {
    case submitted(CommentData?)
    case rejected(String)
    case failed
  }

  struct CommentWriteResponse: Decodable {
    struct Body: Decodable {
      struct Data: Decodable {
        let things: [ListingChild<CommentData>]?
      }

      let errors: [[String?]]?
      let data: Data?
    }

    let json: Body?

    var errorMessage: String? {
      RedditJSONResponse(json: json.map { .init(errors: $0.errors) }).errorMessage
    }

    var comment: CommentData? {
      json?.data?.things?.first?.data
    }

    var validatedWriteResult: CommentWriteResult {
      if let message = errorMessage {
        return .rejected(message)
      }
      guard let errors = json?.errors, errors.isEmpty,
            let comment, !comment.id.isEmpty
      else {
        return .failed
      }
      return .submitted(comment)
    }
  }

  func newReply(_ message: String, _ destinationID: String, altCredential: RedditCredential? = nil) async -> CommentWriteResult {
    let params = NewReplyPayload(text: message, thing_id: destinationID)
    switch await self.doRequest(
      "\(RedditAPI.redditApiURLBase)/api/comment?raw_json=1",
      method: .post,
      params: params,
      decodable: CommentWriteResponse.self,
      altCredential: altCredential,
      attempt: Self.withoutTransientRetries,
    ) {
    case let .success(response):
      return response.validatedWriteResult
    case .failure:
      return .failed
    }
  }

  struct NewReplyPayload: Codable {
    var api_type = "json"
    let text: String
    var thing_id: String
  }
}
