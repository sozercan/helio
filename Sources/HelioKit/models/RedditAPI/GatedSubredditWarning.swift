import Foundation

struct GatedSubredditWarning: Equatable, Sendable {
  let subreddit: String
  let message: String
  let webURL: URL?

  private struct Payload: Decodable {
    let reason: String?
    let interstitial_warning_message: String?
  }

  init?(answer data: Data?, requestURL: String) {
    guard let data, !data.isEmpty,
          let payload = try? JSONDecoder().decode(Payload.self, from: data),
          payload.reason?.lowercased() == "gated",
          let subreddit = Self.subredditName(from: requestURL)
    else { return nil }
    let text = payload.interstitial_warning_message?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.subreddit = subreddit
    message = (text?.isEmpty == false ? text : nil) ?? "r/\(subreddit) requires acknowledging Reddit's content warning before viewing."
    webURL = URL(string: "https://www.reddit.com/r/\(subreddit)/")
  }

  static func subredditName(from url: String) -> String? {
    guard let path = URLComponents(string: url)?.path else { return nil }
    let segments = path.split(separator: "/").map(String.init)
    guard segments.count >= 2, segments[0].lowercased() == "r" else { return nil }
    let sub = segments[1].lowercased()
    guard sub != "all", sub != "popular", !sub.contains("+") else { return nil }
    return sub
  }
}
