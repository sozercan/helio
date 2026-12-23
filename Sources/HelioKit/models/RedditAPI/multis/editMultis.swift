import Alamofire
import Foundation
import os

extension RedditAPI {
  static func multiPath(owner: String, name: String) -> String {
    "/user/\(owner)/m/\(name)"
  }

  static func multiEndpoint(_ path: String, subreddit: String? = nil) -> String {
    var trimmed = Substring(path)
    while trimmed.hasSuffix("/") {
      trimmed = trimmed.dropLast()
    }
    let base = "/api/multi\(trimmed)"
    return subreddit.map { "\(base)/r/\($0)" } ?? base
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

  private func runMultiRequest(_ endpoint: String, method: HTTPMethod, payload: MultiModelPayload?, altCredential: RedditCredential?) async -> Bool {
    let url = "\(RedditAPI.redditApiURLBase)\(endpoint)"
    let result = if let payload {
      await doRequest(url, method: method, params: payload, altCredential: altCredential)
    } else {
      await doRequest(url, method: method, params: [String: String](), altCredential: altCredential)
    }
    let succeeded = Self.multiRequestSucceeded(result)
    if !succeeded, case let .failure(error) = result {
      Logger(subsystem: "com.sertacozercan.helio", category: "Multis")
        .error("Multireddit \(method.rawValue, privacy: .public) request failed with status \(error.responseCode ?? -1, privacy: .public): \(error.localizedDescription, privacy: .public)")
    }
    return succeeded
  }

  static func multiRequestSucceeded(_ result: Result<String, AFError>) -> Bool {
    switch result {
    case .success: true
    case .failure(.responseSerializationFailed(reason: .inputDataNilOrZeroLength)): true
    case .failure: false
    }
  }

  enum CreateMultiResult: Equatable {
    case created, alreadyExists, failed
  }

  static func createMultiOutcome(posted: Bool, existedBefore: Bool?, existsAfter: Bool?) -> CreateMultiResult {
    if existedBefore == true {
      return .alreadyExists
    }
    if posted {
      return .created
    }
    return existedBefore == false && existsAfter == true ? .created : .failed
  }

  func createMulti(named displayName: String, owner: String, altCredential: RedditCredential? = nil) async -> CreateMultiResult {
    let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    let name = Self.multiName(from: trimmed)
    guard !name.isEmpty, let model = multiModel(["display_name": trimmed, "visibility": "private", "subreddits": []]) else { return .failed }
    let path = Self.multiPath(owner: owner, name: name)
    let key = Self.normalizedMultiPath(path)
    let existedBefore = await myMultiPaths(altCredential: altCredential).map { $0.contains(key) }
    if existedBefore == true {
      return .alreadyExists
    }
    let posted = await runMultiRequest(Self.multiEndpoint(path), method: .post, payload: model, altCredential: altCredential)
    let existsAfter = posted || existedBefore == nil ? nil : await myMultiPaths(altCredential: altCredential).map { $0.contains(key) }
    return Self.createMultiOutcome(posted: posted, existedBefore: existedBefore, existsAfter: existsAfter)
  }

  func deleteMulti(path: String, altCredential: RedditCredential? = nil) async -> Bool {
    if await runMultiRequest(Self.multiEndpoint(path), method: .delete, payload: nil, altCredential: altCredential) {
      return true
    }
    guard let paths = await myMultiPaths(altCredential: altCredential) else { return false }
    return !paths.contains(Self.normalizedMultiPath(path))
  }

  static func normalizedMultiPath(_ path: String) -> String {
    var trimmed = Substring(path.lowercased())
    while trimmed.hasSuffix("/") {
      trimmed = trimmed.dropLast()
    }
    return String(trimmed)
  }

  private func myMultiPaths(altCredential: RedditCredential?) async -> Set<String>? {
    switch await doRequest("\(RedditAPI.redditApiURLBase)/api/multi/mine", method: .get, params: FetchMyMultisPayload(expand_srs: false), paramsLocation: .queryString, decodable: [MultiContainerResponse].self, altCredential: altCredential) {
    case let .success(data): Set(data.compactMap { $0.data.map { Self.normalizedMultiPath($0.path) } })
    case .failure: nil
    }
  }

  func addSubreddit(_ subreddit: String, toMulti path: String, altCredential: RedditCredential? = nil) async -> Bool {
    guard let name = SubredditName(subreddit), let model = multiModel(["name": name.name]) else { return false }
    if await runMultiRequest(Self.multiEndpoint(path, subreddit: name.name), method: .put, payload: model, altCredential: altCredential) {
      return true
    }
    return await multiSubredditNames(path, altCredential: altCredential)?.contains(name) == true
  }

  func removeSubreddit(_ subreddit: String, fromMulti path: String, altCredential: RedditCredential? = nil) async -> Bool {
    guard let name = SubredditName(subreddit) else { return false }
    if await runMultiRequest(Self.multiEndpoint(path, subreddit: name.name), method: .delete, payload: nil, altCredential: altCredential) {
      return true
    }
    guard let names = await multiSubredditNames(path, altCredential: altCredential) else { return false }
    return !names.contains(name)
  }

  private func multiSubredditNames(_ path: String, altCredential: RedditCredential?) async -> Set<SubredditName>? {
    switch await doRequest("\(RedditAPI.redditApiURLBase)\(Self.multiEndpoint(path))", method: .get, decodable: MultiContainerResponse.self, altCredential: altCredential) {
    case let .success(response): response.data.map { Set(($0.subreddits ?? []).compactMap { SubredditName($0.name) }) }
    case .failure: nil
    }
  }

  struct WikiPageResponse: Decodable {
    struct Page: Decodable {
      let content_md: String?
    }

    let data: Page?
  }

  enum WikiResult: Equatable {
    case page(String)
    case unavailable
    case failed
  }

  static func wikiResult(content: String?, statusCode: Int?) -> WikiResult {
    if let content {
      return content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .unavailable : .page(content)
    }
    if let statusCode, [403, 404].contains(statusCode) {
      return .unavailable
    }
    return .failed
  }

  func fetchWikiPage(_ subreddit: String, page: String = "index", altCredential: RedditCredential? = nil) async -> WikiResult {
    switch await doRequest("\(RedditAPI.redditApiURLBase)/r/\(subreddit)/wiki/\(page).json?raw_json=1", method: .get, decodable: WikiPageResponse.self, altCredential: altCredential) {
    case let .success(response): Self.wikiResult(content: response.data?.content_md, statusCode: nil)
    case let .failure(error): Self.wikiResult(content: nil, statusCode: error.responseCode)
    }
  }

  static func canEditMulti(path: String?, userName: String?) -> Bool {
    guard let path, let userName, !userName.isEmpty else { return false }
    return path.lowercased().hasPrefix("/user/\(userName.lowercased())/m/")
  }
}
