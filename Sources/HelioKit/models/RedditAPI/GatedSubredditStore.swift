import Foundation
import Synchronization

struct GatedSubredditWarning: Equatable, Sendable {
  let subreddit: String
  let message: String
  let webURL: URL?
}

final class GatedSubredditStore: Sendable {
  static let shared = GatedSubredditStore()

  private struct WarningKey: Hashable, Sendable {
    let authorization: RedditCredential.AuthorizationID?
    let subreddit: String
  }

  private let warnings = Mutex<[WarningKey: GatedSubredditWarning]>([:])

  private struct GatedPayload: Decodable {
    let reason: String?
    let message: String?
    let interstitial_warning_message: String?
  }

  static func parse(from data: Data?, subreddit: String) -> GatedSubredditWarning? {
    guard let data, !data.isEmpty,
          let payload = try? JSONDecoder().decode(GatedPayload.self, from: data),
          payload.reason?.lowercased() == "gated"
    else { return nil }
    let normalized = Self.normalize(subreddit)
    guard !normalized.isEmpty else { return nil }
    let text = payload.interstitial_warning_message?.trimmingCharacters(in: .whitespacesAndNewlines)
    let fallback = "r/\(normalized) requires acknowledging Reddit's content warning before viewing."
    let displayMessage = (text?.isEmpty == false ? text : nil) ?? fallback
    let webURL = URL(string: "https://www.reddit.com/r/\(normalized)/")
    return GatedSubredditWarning(subreddit: normalized, message: displayMessage, webURL: webURL)
  }

  static func normalize(_ raw: String) -> String {
    var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if value.hasPrefix("/") {
      value.removeFirst()
    }
    if value.lowercased().hasPrefix("r/") {
      value.removeFirst(2)
    }
    if let slash = value.firstIndex(of: "/") {
      value = String(value[..<slash])
    }
    return value.lowercased()
  }

  func record(_ warning: GatedSubredditWarning, authorization: RedditCredential.AuthorizationID? = nil) {
    let key = WarningKey(authorization: authorization, subreddit: warning.subreddit)
    warnings.withLock { $0[key] = warning }
  }

  func clear(subreddit: String, authorization: RedditCredential.AuthorizationID? = nil) {
    let key = WarningKey(authorization: authorization, subreddit: Self.normalize(subreddit))
    warnings.withLock { _ = $0.removeValue(forKey: key) }
  }

  func warning(for subreddit: String, authorization: RedditCredential.AuthorizationID? = nil) -> GatedSubredditWarning? {
    let key = WarningKey(authorization: authorization, subreddit: Self.normalize(subreddit))
    return warnings.withLock { $0[key] }
  }

  static func subredditName(from url: String) -> String? {
    guard let path = URLComponents(string: url)?.path else { return nil }
    let segments = path.split(separator: "/").map(String.init)
    guard segments.count >= 2, segments[0].lowercased() == "r" else { return nil }
    let sub = segments[1].lowercased()
    guard !sub.isEmpty, sub != "all", sub != "popular", !sub.contains("+") else { return nil }
    return sub
  }

  static func isListingOrSearchURL(_ url: String) -> Bool {
    guard let path = URLComponents(string: url)?.path else { return false }
    let segments = path.split(separator: "/").map { String($0).lowercased() }
    guard segments.count >= 2, segments[0] == "r" else { return false }
    if segments.count == 2 {
      return true
    }
    let tail = segments[2]
    let listingSegments: Set = [
      "best", "best.json", "hot", "hot.json", "new", "new.json",
      "rising", "rising.json", "top", "top.json", "controversial", "controversial.json",
      "search", "search.json",
    ]
    return listingSegments.contains(tail)
  }
}
