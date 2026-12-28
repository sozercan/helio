import Defaults
import Foundation

struct ContentFilterDefSettings: Equatable, Hashable, Codable, Defaults.Serializable {
  var mutedKeywords: [String: Date] = [:]
  var keywords: [String] = []
  var users: [String] = []
  var domains: [String] = []
  var flairs: [String] = []
  var hideNSFW = false
  var hideSpoilers = false

  enum CodingKeys: String, CodingKey {
    case mutedKeywords, keywords, users, domains, flairs, hideNSFW, hideSpoilers
  }

  init(keywords: [String] = [], users: [String] = [], domains: [String] = [], flairs: [String] = [], hideNSFW: Bool = false, hideSpoilers: Bool = false) {
    self.keywords = keywords
    self.users = users
    self.domains = domains
    self.flairs = flairs
    self.hideNSFW = hideNSFW
    self.hideSpoilers = hideSpoilers
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    mutedKeywords = try container.decodeIfPresent([String: Date].self, forKey: .mutedKeywords) ?? [:]
    keywords = try container.decodeIfPresent([String].self, forKey: .keywords) ?? []
    users = try container.decodeIfPresent([String].self, forKey: .users) ?? []
    domains = try container.decodeIfPresent([String].self, forKey: .domains) ?? []
    flairs = try container.decodeIfPresent([String].self, forKey: .flairs) ?? []
    hideNSFW = try container.decodeIfPresent(Bool.self, forKey: .hideNSFW) ?? false
    hideSpoilers = try container.decodeIfPresent(Bool.self, forKey: .hideSpoilers) ?? false
  }

  var isEmpty: Bool {
    !mutedKeywords.values.contains(where: { $0 > Date() }) && keywords.isEmpty && users.isEmpty && domains.isEmpty && flairs.isEmpty && !hideNSFW && !hideSpoilers
  }
}

struct ContentFilter: Sendable {
  private let keywordPatterns: [NSRegularExpression]
  private let users: Set<String>
  private let domains: [String]
  private let flairs: Set<String>
  private let hideNSFW: Bool
  private let hideSpoilers: Bool

  static let none = ContentFilter(ContentFilterDefSettings())

  init(_ settings: ContentFilterDefSettings, now: Date = Date()) {
    let active = settings.mutedKeywords.compactMap { $0.value > now ? $0.key : nil }
    keywordPatterns = Self.patterns(for: settings.keywords + active)
    users = Set(settings.users.map { Self.normalizedUser($0) }.filter { !$0.isEmpty })
    domains = settings.domains.map { Self.normalizedDomain($0) }.filter { !$0.isEmpty }
    flairs = Set(settings.flairs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
    hideNSFW = settings.hideNSFW
    hideSpoilers = settings.hideSpoilers
  }

  var isEmpty: Bool {
    keywordPatterns.isEmpty && users.isEmpty && domains.isEmpty && flairs.isEmpty && !hideNSFW && !hideSpoilers
  }

  func hides(_ subreddit: SubredditData) -> Bool {
    hideNSFW && (subreddit.over18 ?? false)
  }

  func hides(_ post: PostData) -> Bool {
    if hideNSFW || hideSpoilers {
      let sensitivity = post.sensitivity
      if hideNSFW && sensitivity.contains(.nsfw) || hideSpoilers && sensitivity.contains(.spoiler) {
        return true
      }
    }
    if !users.isEmpty, users.contains(post.author.lowercased()) {
      return true
    }
    if !flairs.isEmpty, let flair = post.link_flair_text?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), flairs.contains(flair) {
      return true
    }
    if !domains.isEmpty {
      let domain = post.domain.lowercased()
      if domains.contains(where: { domain == $0 || domain.hasSuffix(".\($0)") }) {
        return true
      }
    }
    if !keywordPatterns.isEmpty {
      let title = post.title
      let range = NSRange(title.startIndex..., in: title)
      if keywordPatterns.contains(where: { $0.firstMatch(in: title, range: range) != nil }) {
        return true
      }
    }
    return false
  }

  static func normalizedUser(_ name: String) -> String {
    var cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    for prefix in ["/u/", "u/", "@"] where cleaned.hasPrefix(prefix) {
      cleaned = String(cleaned.dropFirst(prefix.count))
      break
    }
    return cleaned
  }

  static func normalizedDomain(_ domain: String) -> String {
    var cleaned = domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if let host = URL(string: cleaned.contains("://") ? cleaned : "https://\(cleaned)")?.host() {
      cleaned = host
    }
    if cleaned.hasPrefix("www.") {
      cleaned = String(cleaned.dropFirst(4))
    }
    return cleaned
  }

  private static func patterns(for keywords: [String]) -> [NSRegularExpression] {
    let batchSize = 256
    return stride(from: 0, to: keywords.count, by: batchSize).flatMap { start -> [NSRegularExpression] in
      let literals = keywords[start...].prefix(batchSize).compactMap { keyword -> String? in
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : NSRegularExpression.escapedPattern(for: trimmed)
      }
      guard !literals.isEmpty else { return [] }
      if let combined = pattern(literals.joined(separator: "|")) {
        return [combined]
      }
      return literals.compactMap(pattern)
    }
  }

  private static func pattern(_ alternatives: String) -> NSRegularExpression? {
    try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}_])(?:\(alternatives))(?![\\p{L}\\p{N}_])", options: [.caseInsensitive])
  }
}
