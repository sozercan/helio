import Foundation

struct PerFeed<Value: Codable & Hashable>: Encodable, Hashable {
  private static var idPrefix: String {
    ThingID.Kind.subreddit.rawValue + "_"
  }

  private var values: [String: Value] = [:]

  init() {}

  init(stored: [String: Value], keepsBuiltInFeeds: Bool = false) {
    let current = Feed.subredditPrefix
    for (key, value) in stored.sorted(by: { ($0.key.hasPrefix(current) ? 1 : 0, $0.key) < ($1.key.hasPrefix(current) ? 1 : 0, $1.key) }) {
      if key.hasPrefix(Self.idPrefix) || (keepsBuiltInFeeds && Feed(key: key)?.isBuiltIn == true) {
        values[key] = value
      } else if let name = SubredditName(key) {
        values[Feed.subreddit(name).key] = value
        if key.wholeMatch(of: /(?=.*[0-9])[a-z0-9]{5,7}/) != nil {
          values[Self.idPrefix + key] = value
        }
      }
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(values)
  }

  subscript(feed: Feed) -> Value? {
    get { values.isEmpty ? nil : values[feed.key] }
    set { values[feed.key] = newValue }
  }

  subscript(feed: Feed, orID id: String?) -> Value? {
    self[feed] ?? id.flatMap { values[$0.hasPrefix(Self.idPrefix) ? $0 : Self.idPrefix + $0] }
  }

  mutating func merge(_ other: PerFeed) {
    values.merge(other.values) { $1 }
  }

  var hasIDs: Bool {
    values.keys.contains { $0.hasPrefix(Self.idPrefix) }
  }

  mutating func replaceIDs(_ names: [String: SubredditName], overwriting: Bool) {
    for id in values.keys where id.hasPrefix(Self.idPrefix) {
      guard let name = names[id] else { continue }
      let value = values.removeValue(forKey: id)
      let key = Feed.subreddit(name).key
      if overwriting || values[key] == nil {
        values[key] = value
      }
    }
  }
}
