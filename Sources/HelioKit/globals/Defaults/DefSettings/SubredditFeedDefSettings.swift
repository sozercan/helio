import Defaults

struct SubredditFeedDefSettings: Equatable, Hashable, Codable, Defaults.Serializable {
  var preferredSort: SubListingSortOption = .best
  var preferredSearchSort: SubListingSortOption = .best
  var compactPerSubreddit: [String: Bool] = .init()
  var blurNSFWPerSubreddit: [String: Bool] = .init() {
    didSet {
      if blurNSFWPerSubreddit.keys.contains(where: { $0 != $0.lowercased() }) {
        blurNSFWPerSubreddit = Self.normalizedMap(blurNSFWPerSubreddit)
      }
    }
  }

  var showHiddenPerSubreddit: [String: Bool] = .init() {
    didSet {
      if showHiddenPerSubreddit.keys.contains(where: { $0 != $0.lowercased() }) {
        showHiddenPerSubreddit = Self.normalizedMap(showHiddenPerSubreddit)
      }
    }
  }

  var chunkLoadSize: Int = 25
  var perSubredditSort: Bool = false
  var showPrefixOnFeedTitle: Bool = true
  var subredditSorts: [String: SubListingSortOption] = .init()

  func sortKey(for subreddit: Subreddit) -> String? {
    guard perSubredditSort, !subreddit.isFeed else { return nil }
    let name = subreddit.rawSubredditName.lowercased()
    guard !name.isEmpty, !name.contains("+"), !name.contains("/"), name != "mod", name != "friends" else { return nil }
    return "r/\(name)"
  }

  func initialSort(for subreddit: Subreddit) -> SubListingSortOption {
    guard let key = sortKey(for: subreddit) else { return preferredSort }
    if let saved = subredditSorts[key] {
      return saved
    }
    for alias in subreddit.settingsLookupKeys {
      if let saved = subredditSorts[alias] ?? subredditSorts[alias.lowercased()] {
        return saved
      }
    }
    return preferredSort
  }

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
    blurNSFWPerSubreddit = try Self.normalizedMap(container.decodeIfPresent([String: Bool].self, forKey: .blurNSFWPerSubreddit) ?? .init())
    showHiddenPerSubreddit = try Self.normalizedMap(container.decodeIfPresent([String: Bool].self, forKey: .showHiddenPerSubreddit) ?? .init())
    chunkLoadSize = try container.decodeIfPresent(Int.self, forKey: .chunkLoadSize) ?? 25
    perSubredditSort = try container.decodeIfPresent(Bool.self, forKey: .perSubredditSort) ?? false
    showPrefixOnFeedTitle = try container.decodeIfPresent(Bool.self, forKey: .showPrefixOnFeedTitle) ?? true
    subredditSorts = try container.decodeIfPresent([String: SubListingSortOption].self, forKey: .subredditSorts) ?? .init()
  }

  private static func normalizedMap(_ map: [String: Bool]) -> [String: Bool] {
    var result: [String: Bool] = [:]
    result.reserveCapacity(map.count)
    for (key, value) in map {
      let lowered = key.lowercased()
      if result[lowered] == nil || key == lowered {
        result[lowered] = value
      }
    }
    return result
  }

  private static func lookupBool(in map: [String: Bool], for subKeys: [String]) -> Bool? {
    guard !map.isEmpty else { return nil }
    for key in subKeys where !key.isEmpty {
      if let value = map[key] {
        return value
      }
      let lowered = key.lowercased()
      if let value = map[lowered] {
        return value
      }
    }
    return nil
  }

  private static func setBool(_ value: Bool, in map: inout [String: Bool], canonicalKey: String, aliases: [String]) {
    let loweredAliases = Set(aliases.map { $0.lowercased() }.filter { !$0.isEmpty })
    for existingKey in Array(map.keys) where loweredAliases.contains(existingKey.lowercased()) {
      map.removeValue(forKey: existingKey)
    }
    map[canonicalKey.lowercased()] = value
  }

  func effectiveBlurNSFW(for subKeys: [String], globalDefault: Bool) -> Bool {
    Self.lookupBool(in: blurNSFWPerSubreddit, for: subKeys) ?? globalDefault
  }

  func effectiveBlurNSFW(for data: PostData?, fallbackKeys: [String] = [], globalDefault: Bool) -> Bool {
    guard let data else {
      return effectiveBlurNSFW(for: fallbackKeys, globalDefault: globalDefault)
    }
    let outerKeys = Self.postSubredditLookupKeys(
      subredditID: data.subreddit_id,
      subredditName: data.subreddit,
    ) + fallbackKeys
    let outerOver18 = data.over_18 ?? false
    if let original = data.crosspostOriginal {
      let originalOver18 = original.over_18 ?? false
      let originalKeys = Self.postSubredditLookupKeys(
        subredditID: original.subreddit_id,
        subredditName: original.subreddit,
      )
      if outerOver18, originalOver18 {
        return effectiveBlurNSFW(for: outerKeys, globalDefault: globalDefault)
          || effectiveBlurNSFW(for: originalKeys, globalDefault: globalDefault)
      }
      if originalOver18 {
        return effectiveBlurNSFW(for: originalKeys, globalDefault: globalDefault)
      }
      if outerOver18 {
        return effectiveBlurNSFW(for: outerKeys, globalDefault: globalDefault)
      }
    }
    return effectiveBlurNSFW(for: outerKeys, globalDefault: globalDefault)
  }

  func veil(for data: PostData?, fallbackKeys: [String] = [], blurNSFW: Bool, blurSpoilers: Bool) -> Sensitivity? {
    guard let data else { return nil }
    let blurNSFW = effectiveBlurNSFW(for: data, fallbackKeys: fallbackKeys, globalDefault: blurNSFW)
    return Sensitivity.veil(over: data.sensitivity, blurNSFW: blurNSFW, blurSpoilers: blurSpoilers)
  }

  mutating func setBlurNSFW(_ value: Bool, canonicalKey: String, aliases: [String]) {
    Self.setBool(value, in: &blurNSFWPerSubreddit, canonicalKey: canonicalKey, aliases: aliases)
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
    Self.lookupBool(in: showHiddenPerSubreddit, for: subKeys) ?? false
  }

  mutating func setShowHidden(_ value: Bool, canonicalKey: String, aliases: [String]) {
    Self.setBool(value, in: &showHiddenPerSubreddit, canonicalKey: canonicalKey, aliases: aliases)
  }
}
