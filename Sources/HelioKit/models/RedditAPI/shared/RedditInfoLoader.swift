import Alamofire
import Foundation
import os

actor RedditInfoLoader {
  static let shared = RedditInfoLoader()

  static let batchSize = 100
  static let coalesceDelay: Duration = .milliseconds(30)
  static let maxAge: TimeInterval = 5 * 60

  enum Thing: Sendable {
    case post(PostData)
    case comment(CommentData)
    case subreddit(SubredditData)
  }

  enum Target: Hashable, Sendable {
    case fullname(String)
    case subredditName(String)
  }

  struct Key: Hashable, Sendable {
    let account: RedditCredential.AuthorizationID
    let target: Target
  }

  typealias Fetch = @Sendable (_ fullnames: [String], _ subredditNames: [String], _ account: RedditCredential) async -> [Thing]?

  private let fetch: Fetch
  private let currentAccount: @Sendable () async -> RedditCredential?
  private let authorizationIsCurrent: @Sendable (RedditCredential) async -> Bool
  private var cache: [Key: (thing: Thing, date: Date)] = [:]
  private var pending: Set<Key> = []
  private var accounts: [RedditCredential.AuthorizationID: RedditCredential] = [:]
  private var flush: Task<Void, Never>?
  private var inFlight: [Key: Task<Void, Never>] = [:]

  init(
    currentAccount: @escaping @Sendable () async -> RedditCredential? = {
      await MainActor.run { RedditCredentialsManager.shared.selectedCredential }
    },
    authorizationIsCurrent: @escaping @Sendable (RedditCredential) async -> Bool = { account in
      await MainActor.run { RedditCredentialsManager.shared.credentials.contains { $0.authorizationID == account.authorizationID } }
    },
    fetch: @escaping Fetch = { fullnames, names, account in
      await RedditAPI.shared.fetchInfoThings(fullnames: fullnames, subredditNames: names, account: account)
    },
  ) {
    self.currentAccount = currentAccount
    self.authorizationIsCurrent = authorizationIsCurrent
    self.fetch = fetch
  }

  func post(_ fullname: String) async -> PostData? {
    if case let .post(data) = await thing(.fullname(fullname)) {
      data
    } else {
      nil
    }
  }

  func comment(_ fullname: String) async -> CommentData? {
    if case let .comment(data) = await thing(.fullname(fullname)) {
      data
    } else {
      nil
    }
  }

  func subreddit(named name: String) async -> SubredditData? {
    if case let .subreddit(data) = await thing(.subredditName(name.lowercased())) {
      data
    } else {
      nil
    }
  }

  func thing(_ target: Target) async -> Thing? {
    guard let account = await currentAccount(), let authorization = account.authorizationID else { return nil }
    let key = Key(account: authorization, target: target)
    if let cached = cache[key], Date().timeIntervalSince(cached.date) < Self.maxAge {
      guard await authorizationIsCurrent(account) else {
        cache[key] = nil
        return nil
      }
      return cached.thing
    }
    if inFlight[key] == nil {
      accounts[authorization] = account
      pending.insert(key)
      let flush = flush ?? Task {
        try? await Task.sleep(for: Self.coalesceDelay)
        await self.sendPending()
      }
      self.flush = flush
      inFlight[key] = flush
    }
    await inFlight[key]?.value
    guard await authorizationIsCurrent(account) else {
      cache[key] = nil
      return nil
    }
    return cache[key]?.thing
  }

  private func sendPending() async {
    let keys = Array(pending)
    let accounts = accounts
    self.accounts = [:]
    pending = []
    flush = nil
    func batches(_ list: [String]) -> [[String]] {
      stride(from: 0, to: list.count, by: Self.batchSize).map { Array(list[$0 ..< min($0 + Self.batchSize, list.count)]) }
    }
    struct Request {
      let account: RedditCredential.AuthorizationID
      let fullnames: [String]
      let names: [String]
    }
    var requests: [Request] = []
    for (account, accountKeys) in Dictionary(grouping: keys, by: \.account) {
      var fullnames: [String] = []
      var names: [String] = []
      for key in accountKeys {
        switch key.target {
        case let .fullname(fullname): fullnames.append(fullname)
        case let .subredditName(name): names.append(name)
        }
      }
      requests += batches(fullnames).map { Request(account: account, fullnames: $0, names: []) }
        + batches(names).map { Request(account: account, fullnames: [], names: $0) }
    }
    let results = await withTaskGroup(of: (RedditCredential.AuthorizationID, [Thing]).self) { group in
      for request in requests {
        guard let credential = accounts[request.account] else { continue }
        group.addTask { [fetch, authorizationIsCurrent] in
          guard await authorizationIsCurrent(credential) else { return (request.account, []) }
          return await (request.account, fetch(request.fullnames, request.names, credential) ?? [])
        }
      }
      return await group.reduce(into: []) { $0.append($1) }
    }
    let now = Date()
    for (account, things) in results {
      guard let credential = accounts[account], await authorizationIsCurrent(credential) else { continue }
      for thing in things {
        for target in Self.targets(of: thing) {
          cache[Key(account: account, target: target)] = (thing, now)
        }
      }
    }
    for key in keys {
      inFlight[key] = nil
    }
  }

  static func targets(of thing: Thing) -> [Target] {
    switch thing {
    case let .post(data): [.fullname("t3_\(data.id)")]
    case let .comment(data): [.fullname("t1_\(data.id)")]
    case let .subreddit(data): [.fullname(data.name), .subredditName((data.display_name ?? "").lowercased())]
    }
  }
}

extension RedditAPI {
  func fetchInfoThings(fullnames: [String], subredditNames: [String], account: RedditCredential, webSessionHost: String? = nil) async -> [RedditInfoLoader.Thing]? {
    let params = subredditNames.isEmpty ? FetchInfoThingsPayload(id: fullnames.joined(separator: ",")) : FetchInfoThingsPayload(sr_name: subredditNames.joined(separator: ","))
    switch await self.doRequest(
      "\(RedditAPI.redditApiURLBase)/api/info\(webSessionHost == nil ? "" : ".json")",
      method: .get,
      params: params,
      paramsLocation: .queryString,
      decodable: InfoListing.self,
      altCredential: account,
      webSessionAuth: .cookie(host: webSessionHost),
    ) {
    case let .success(listing):
      return listing.data?.children?.compactMap(\.thing)
    case let .failure(error):
      Logger(subsystem: "com.sertacozercan.helio", category: "RedditInfo").error("/api/info failed: status \(error.responseCode ?? -1, privacy: .public) \(String(describing: error), privacy: .public)")
      return nil
    }
  }

  struct FetchInfoThingsPayload: Codable {
    var id: String?
    var sr_name: String?
    var raw_json = 1
  }

  struct InfoListing: Decodable {
    struct Children: Decodable {
      let children: [Child]?
    }

    struct Child: Decodable {
      let thing: RedditInfoLoader.Thing?

      enum CodingKeys: CodingKey { case kind, data }

      init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        thing = switch try? container.decode(String.self, forKey: .kind) {
        case "t3": (try? container.decode(PostData.self, forKey: .data)).map { .post($0) }
        case "t1": (try? container.decode(CommentData.self, forKey: .data)).map { .comment($0) }
        case "t5": (try? container.decode(SubredditData.self, forKey: .data)).map { .subreddit($0) }
        default: nil
        }
      }
    }

    let data: Children?
  }
}
