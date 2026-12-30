import Defaults
import Foundation

struct SubredditFeedDefSettings: Equatable, Hashable, Codable, Defaults.Serializable {
  var preferredSort: SubListingSortOption = .best
  var preferredSearchSort: SearchSort = .relevance(.all)
  var layouts = PerFeed<PostLayout>()
  var duoLayouts: [String: PostLayout] = [:]
  var blurNSFWPerSubreddit = PerFeed<Bool>()
  var showHiddenPerSubreddit = PerFeed<Bool>()
  var chunkLoadSize: Int = 25
  var perSubredditSort: Bool = false
  var showPrefixOnFeedTitle: Bool = true
  var subredditSorts = PerFeed<SubListingSortOption>()

  func remembersSort(for feed: Feed) -> Bool {
    perSubredditSort && feed.community != nil
  }

  func initialSort(for feed: Feed) -> SubListingSortOption {
    guard remembersSort(for: feed), let saved = subredditSorts[feed] else { return preferredSort }
    return saved
  }

  func showsHidden(in feed: Feed) -> Bool {
    showHiddenPerSubreddit[feed] ?? false
  }

  enum CodingKeys: String, CodingKey {
    case preferredSort
    case preferredSearchSort
    case layouts
    case duoLayouts
    case blurNSFWPerSubreddit
    case showHiddenPerSubreddit
    case chunkLoadSize
    case perSubredditSort
    case showPrefixOnFeedTitle
    case subredditSorts
  }

  enum OldKeys: String, CodingKey {
    case compactPerSubreddit
  }

  init() {}

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let old = try decoder.container(keyedBy: OldKeys.self)
    preferredSort = try container.decodeIfPresent(SubListingSortOption.self, forKey: .preferredSort) ?? .best
    preferredSearchSort = try container.decodeIfPresent(SearchSort.self, forKey: .preferredSearchSort) ?? .relevance(.all)
    let storedLayouts = try container.decodeIfPresent([String: PostLayout].self, forKey: .layouts)
      ?? old.decodeIfPresent([String: Bool].self, forKey: .compactPerSubreddit)?.mapValues { $0 ? .compact : .large }
    layouts = PerFeed(stored: storedLayouts ?? [:], keepsBuiltInFeeds: true)
    duoLayouts = try container.decodeIfPresent([String: PostLayout].self, forKey: .duoLayouts) ?? [:]
    blurNSFWPerSubreddit = try PerFeed(stored: container.decodeIfPresent([String: Bool].self, forKey: .blurNSFWPerSubreddit) ?? [:])
    showHiddenPerSubreddit = try PerFeed(stored: container.decodeIfPresent([String: Bool].self, forKey: .showHiddenPerSubreddit) ?? [:])
    chunkLoadSize = try container.decodeIfPresent(Int.self, forKey: .chunkLoadSize) ?? 25
    perSubredditSort = try container.decodeIfPresent(Bool.self, forKey: .perSubredditSort) ?? false
    showPrefixOnFeedTitle = try container.decodeIfPresent(Bool.self, forKey: .showPrefixOnFeedTitle) ?? true
    subredditSorts = try PerFeed(stored: container.decodeIfPresent([String: SubListingSortOption].self, forKey: .subredditSorts) ?? [:])
  }

  func blursNSFW(in feed: Feed, globalDefault: Bool) -> Bool {
    blurNSFWPerSubreddit[feed] ?? globalDefault
  }

  private func blursNSFW(from data: PostData, globalDefault: Bool) -> Bool {
    blurNSFWPerSubreddit[Feed(named: data.subreddit), orID: data.subreddit_id] ?? globalDefault
  }

  func blursNSFW(for data: PostData?, listedIn feed: Feed? = nil, globalDefault: Bool) -> Bool {
    let feedDefault = feed.flatMap { blurNSFWPerSubreddit[$0] } ?? globalDefault
    guard let data else { return feedDefault }
    let outer = blursNSFW(from: data, globalDefault: feedDefault)
    guard let original = data.crosspostOriginal, original.over_18 == true else { return outer }
    let inner = blursNSFW(from: original, globalDefault: globalDefault)
    return data.over_18 == true ? outer || inner : inner
  }

  func veil(for data: PostData?, listedIn feed: Feed? = nil, blurNSFW: Bool, blurSpoilers: Bool) -> Sensitivity? {
    guard let data else { return nil }
    let blurNSFW = blursNSFW(for: data, listedIn: feed, globalDefault: blurNSFW)
    return Sensitivity.veil(over: data.sensitivity, blurNSFW: blurNSFW, blurSpoilers: blurSpoilers)
  }

  var hasSubredditIDs: Bool {
    layouts.hasIDs || blurNSFWPerSubreddit.hasIDs || showHiddenPerSubreddit.hasIDs || subredditSorts.hasIDs
  }

  mutating func replaceSubredditIDs(_ names: [String: SubredditName], overwriting: Bool) {
    layouts.replaceIDs(names, overwriting: overwriting)
    blurNSFWPerSubreddit.replaceIDs(names, overwriting: overwriting)
    showHiddenPerSubreddit.replaceIDs(names, overwriting: overwriting)
    subredditSorts.replaceIDs(names, overwriting: overwriting)
  }
}
