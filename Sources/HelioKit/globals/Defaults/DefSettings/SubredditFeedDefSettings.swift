import Defaults

struct SubredditFeedDefSettings: Equatable, Hashable, Codable, Defaults.Serializable {
  var preferredSort: SubListingSortOption = .best
  var preferredSearchSort: SubListingSortOption = .best
  var compactPerSubreddit: [String: Bool] = .init()
  var blurNSFWPerSubreddit: [String: Bool] = .init()
  var showHiddenPerSubreddit: [String: Bool] = .init()
  var chunkLoadSize: Int = 25
  var perSubredditSort: Bool = false
  var showPrefixOnFeedTitle: Bool = true
  var subredditSorts: [String: SubListingSortOption] = .init()

  enum CodingKeys: String, CodingKey {
    case preferredSort
    case preferredSearchSort
    case compactPerSubreddit
    case blurNSFWPerSubreddit
    case showHiddenPerSubreddit
    case chunkLoadSize
    case perSubredditSort
    case showPrefixOnFeedTitle
    case subredditSorts
  }

  init() {}

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    preferredSort = try container.decodeIfPresent(SubListingSortOption.self, forKey: .preferredSort) ?? .best
    preferredSearchSort = try container.decodeIfPresent(SubListingSortOption.self, forKey: .preferredSearchSort) ?? .best
    compactPerSubreddit = try container.decodeIfPresent([String: Bool].self, forKey: .compactPerSubreddit) ?? .init()
    blurNSFWPerSubreddit = try container.decodeIfPresent([String: Bool].self, forKey: .blurNSFWPerSubreddit) ?? .init()
    showHiddenPerSubreddit = try container.decodeIfPresent([String: Bool].self, forKey: .showHiddenPerSubreddit) ?? .init()
    chunkLoadSize = try container.decodeIfPresent(Int.self, forKey: .chunkLoadSize) ?? 25
    perSubredditSort = try container.decodeIfPresent(Bool.self, forKey: .perSubredditSort) ?? false
    showPrefixOnFeedTitle = try container.decodeIfPresent(Bool.self, forKey: .showPrefixOnFeedTitle) ?? true
    subredditSorts = try container.decodeIfPresent([String: SubListingSortOption].self, forKey: .subredditSorts) ?? .init()
  }

  func effectiveBlurNSFW(for subKeys: [String], globalDefault: Bool) -> Bool {
    for key in subKeys where !key.isEmpty {
      if let override = blurNSFWPerSubreddit[key] {
        return override
      }
      if let override = blurNSFWPerSubreddit[key.lowercased()] {
        return override
      }
    }
    return globalDefault
  }

  static func postSubredditLookupKeys(subredditID: String?, subredditName: String?) -> [String] {
    var keys: [String] = []
    if let subID = subredditID, !subID.isEmpty {
      keys.append(subID)
      if subID.hasPrefix("t5_") {
        let bare = String(subID.dropFirst(3))
        if !bare.isEmpty {
          keys.append(bare)
        }
      }
    }
    if let name = subredditName, !name.isEmpty {
      keys.append(name)
      keys.append(name.lowercased())
    }
    return keys
  }

  func showHiddenEnabled(for subKeys: [String]) -> Bool {
    for key in subKeys where !key.isEmpty {
      if let enabled = showHiddenPerSubreddit[key] {
        return enabled
      }
      if let enabled = showHiddenPerSubreddit[key.lowercased()] {
        return enabled
      }
    }
    return false
  }
}
