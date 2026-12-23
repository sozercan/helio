import Foundation

struct FlairRichtext: Codable, Hashable, Sendable {
  var e: String?
  var a: String?
  var u: String?
  var t: String?
}

struct FlairLabel: Hashable, Sendable {
  enum Segment: Hashable, Sendable {
    case text(String)
    case emoji(name: String, url: URL)
  }

  let segments: [Segment]

  init?(_ raw: String?, richtext: [FlairRichtext]? = nil) {
    guard let raw else { return nil }
    let emojis = Self.emojiURLs(in: richtext)
    var segments: [Segment] = []
    func append(_ text: Substring) {
      let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
      if !text.isEmpty {
        segments.append(.text(text))
      }
    }
    var cursor = raw.startIndex
    for match in raw.matches(of: /:([A-Za-z0-9_+-]+):/) {
      append(raw[cursor ..< match.range.lowerBound])
      let name = String(match.1)
      if let url = emojis[name] ?? emojis[name.lowercased()] {
        segments.append(.emoji(name: name, url: url))
      }
      cursor = match.range.upperBound
    }
    append(raw[cursor...])
    guard !segments.isEmpty else { return nil }
    self.segments = segments
  }

  var text: String {
    segments.compactMap { segment in
      if case let .text(text) = segment {
        text
      } else {
        nil
      }
    }.joined(separator: " ")
  }

  private static func emojiURLs(in richtext: [FlairRichtext]?) -> [String: URL] {
    var urls: [String: URL] = [:]
    for part in richtext ?? [] where part.e == "emoji" {
      guard let token = part.a, let link = part.u, let url = URL(string: link),
            ["http", "https"].contains(url.scheme?.lowercased() ?? "")
      else { continue }
      let name = token.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
      guard !name.isEmpty else { continue }
      urls[name] = url
    }
    return urls
  }
}
