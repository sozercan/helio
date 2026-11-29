import Alamofire
import Foundation

extension RedditAPI {
  static func multiPath(owner: String, name: String) -> String {
    "/user/\(owner)/m/\(name)"
  }

  static func multiName(from displayName: String) -> String {
    String(displayName.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "_" }.prefix(50))
  }

  struct MultiModelPayload: Encodable {
    let model: String
  }

  private func multiModel(_ fields: [String: Any]) -> MultiModelPayload? {
    guard let data = try? JSONSerialization.data(withJSONObject: fields), let json = String(bytes: data, encoding: .utf8) else { return nil }
    return MultiModelPayload(model: json)
  }

  private func runMultiRequest(_ path: String, method: HTTPMethod, payload: MultiModelPayload?, altCredential: RedditCredential?) async -> Bool {
    let url = "\(RedditAPI.redditApiURLBase)/api/multi\(path)"
    let result = if let payload {
      await doRequest(url, method: method, params: payload, altCredential: altCredential)
    } else {
      await doRequest(url, method: method, params: [String: String](), altCredential: altCredential)
    }
    switch result {
    case .success: return true
    case .failure: return false
    }
  }

  func createMulti(named displayName: String, owner: String, altCredential: RedditCredential? = nil) async -> Bool {
    let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    let name = Self.multiName(from: trimmed)
    guard !name.isEmpty, let model = multiModel(["display_name": trimmed, "visibility": "private", "subreddits": []]) else { return false }
    return await runMultiRequest(Self.multiPath(owner: owner, name: name), method: .post, payload: model, altCredential: altCredential)
  }

  func deleteMulti(path: String, altCredential: RedditCredential? = nil) async -> Bool {
    await runMultiRequest(path, method: .delete, payload: nil, altCredential: altCredential)
  }

  func addSubreddit(_ subreddit: String, toMulti path: String, altCredential: RedditCredential? = nil) async -> Bool {
    let name = UserCollectionsStore.cleanedSubredditName(subreddit)
    guard !name.isEmpty, let model = multiModel(["name": name]) else { return false }
    return await runMultiRequest("\(path)/r/\(name)", method: .put, payload: model, altCredential: altCredential)
  }

  func removeSubreddit(_ subreddit: String, fromMulti path: String, altCredential: RedditCredential? = nil) async -> Bool {
    await runMultiRequest("\(path)/r/\(subreddit)", method: .delete, payload: nil, altCredential: altCredential)
  }

  struct WikiPageResponse: Decodable {
    struct Page: Decodable {
      let content_md: String?
    }

    let data: Page?
  }

  func fetchWikiPage(_ subreddit: String, page: String = "index", altCredential: RedditCredential? = nil) async -> String? {
    switch await doRequest("\(RedditAPI.redditApiURLBase)/r/\(subreddit)/wiki/\(page).json?raw_json=1", method: .get, decodable: WikiPageResponse.self, altCredential: altCredential) {
    case let .success(response): response.data?.content_md
    case .failure: nil
    }
  }
}
