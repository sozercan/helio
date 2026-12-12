import Alamofire
import Foundation

extension RedditAPI {
  func readMessage(_ fullname: String, altCredential: RedditCredential? = nil) async -> Bool? {
    let params = ReadMessagePayload(id: fullname)
    let result = await self.doRequest("\(RedditAPI.redditApiURLBase)/api/read_message?raw_json=1", method: .post, params: params, altCredential: altCredential)
    switch result {
    case .success:
      return true
    case .failure:
      return nil
    }
  }

  func readAllMessages(altCredential: RedditCredential? = nil) async -> Bool {
    switch await self.doRequest("\(RedditAPI.redditApiURLBase)/api/read_all_messages", method: .post, params: ReadAllMessagesPayload(), altCredential: altCredential) {
    case .success:
      true
    case .failure(.responseSerializationFailed(reason: .inputDataNilOrZeroLength)):
      true
    case .failure:
      false
    }
  }

  struct ReadAllMessagesPayload: Codable {
    var raw_json = 1
  }

  struct ReadMessagePayload: Codable {
    var id: String
  }
}
