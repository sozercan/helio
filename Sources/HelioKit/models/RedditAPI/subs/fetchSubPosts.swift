import Alamofire
import Defaults
import Foundation

extension RedditAPI {
  static func supportsShowAll(subredditPath raw: String) -> Bool {
    var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.hasPrefix("/r/") {
      trimmed = String(trimmed.dropFirst(3))
    } else if trimmed.hasPrefix("r/") {
      trimmed = String(trimmed.dropFirst(2))
    }
    trimmed = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    guard !trimmed.isEmpty, !trimmed.contains("+"), !trimmed.contains("/") else {
      return false
    }
    let lowered = trimmed.lowercased()
    let virtualFeeds: Set = ["home", forYouKeyword.lowercased(), "all", "popular", "saved", savedKeyword.lowercased(), discoverKeyword.lowercased(), "mod", "friends"]
    return !virtualFeeds.contains(lowered)
  }

  static func resolvedShowParameter(subredditPath: String, showAll: Bool, isWebSession: Bool) -> String? {
    guard showAll, !isWebSession, supportsShowAll(subredditPath: subredditPath) else {
      return nil
    }
    return "all"
  }

  func fetchSubPosts(_ id: String, limit: Int = Defaults[.SubredditFeedDefSettings].chunkLoadSize, sort: SubListingSortOption = .best, after: String? = nil, showAll: Bool = false, altCredential: RedditCredential? = nil) async -> ([ListingChild<Either<PostData, CommentData>>]?, String?)? {
    let account = if let altCredential {
      altCredential
    } else {
      await captureAccount()
    }
    guard let account, let subID = buildSubID(id, sort, after, account: account) else { return nil }
    let showParam = Self.resolvedShowParameter(subredditPath: id, showAll: showAll, isWebSession: account.isWebSession)
    let params = FetchSubPostsPayload(limit: limit, after: after, show: showParam)

    let urlString = "\(RedditAPI.redditApiURLBase)\(subID)".replacingOccurrences(of: " ", with: "%20")

    switch await self.doRequest(urlString, method: .get, params: params, paramsLocation: .queryString, decodable: Listing<Either<PostData, CommentData>>.self, altCredential: account) {
    case let .success(data):
      return (data.data?.children, data.data?.after)
    case let .failure(error):
      print(error)
      return nil
    }
  }

  func fetchSavedPosts(_ id: String, after: String? = nil, searchText: String? = nil) async -> [Either<PostData, CommentData>]? {
    guard let account = await captureAccount(), let subID = buildSubID(id, nil, after, searchText, account: account) else { return nil }
    let limit = Defaults[.SubredditFeedDefSettings].chunkLoadSize
    let params = FetchSubsPayload(limit: limit, after: after)

    let urlString = "\(RedditAPI.redditApiURLBase)\(subID)".replacingOccurrences(of: " ", with: "%20")

    switch await self.doRequest(urlString, method: .get, params: params, paramsLocation: .queryString, decodable: Listing<Either<PostData, CommentData>>.self, altCredential: account) {
    case let .success(data):
      return data.data?.children?.map(\.data).compactMap(\.self)
    case let .failure(error):
      print(error)
      return nil
    }
  }

  private func buildSubID(_ id: String, _ sort: SubListingSortOption?, _ after: String?, _ searchText: String? = nil, account: RedditCredential) -> String? {
    let appendedFileType = ".json"
    var subID = ""

    if id != savedKeyword {
      subID = id == "" ? "/" : id.hasPrefix("/r/") ? id : "/r/\(id)"
    } else if let username = account.userName, !username.isEmpty {
      subID = "/user/\(username)/saved"
    } else {
      return nil
    }

    subID = !subID.hasSuffix("/") ? "\(subID)/" : subID

    if searchText != nil {
      subID += "search\(appendedFileType)"
    } else if let sort {
      subID += Self.listingEndpoint(sort)
    }

    if let searchText {
      subID += subID.contains("?") ? "&q=\(searchText)" : "?q=\(searchText)"
      subID += "&restrict_sr=on"

      let searchSort = Defaults[.SubredditFeedDefSettings].preferredSearchSort
      subID += "&sort=\(searchSort.searchSort)"
      if let range = searchSort.timeRange {
        subID += "&t=\(range.rawValue)"
      }
    }

    if let after {
      subID += subID.contains("?") ? "&after=\(after)" : "?after=\(after)"
    }

    return subID
  }

  static func listingEndpoint(_ sort: SubListingSortOption) -> String {
    switch sort {
    case .best: "best.json"
    case .hot: "hot.json"
    case .new: "new.json"
    case .rising: "rising.json"
    case let .top(range): "top.json?t=\(range.rawValue)"
    case let .controversial(range): "controversial.json?t=\(range.rawValue)"
    }
  }

  struct FetchSubPostsPayload: Codable {
    var limit: Int
    var after: String?
    var count: Int
    var f: String?
    var show: String?
    var raw_json: Int

    init(limit: Int, after: String? = nil, count: Int = 0, flair: String? = nil, show: String? = nil, raw_json: Int = 1) {
      self.limit = limit
      self.after = after
      self.count = count
      if let flair {
        self.f = "flair_name:\"\(flair)\""
      }
      self.show = show
      self.raw_json = raw_json
    }
  }
}
