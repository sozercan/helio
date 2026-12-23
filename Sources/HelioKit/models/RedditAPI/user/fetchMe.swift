import Alamofire
import Foundation

extension RedditAPI {
  func fetchMe(account: RedditCredential, saveToken: Bool = true) async -> UserData? {
    switch await doRequest("\(RedditAPI.redditApiURLBase)/api/v1/me", method: .get, decodable: UserData.self, account: account, saveToken: saveToken) {
    case let .success(data): data
    case .failure: nil
    }
  }
}
