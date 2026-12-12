import Foundation

struct FlairRichtext: Codable, Hashable, Sendable {
  var e: String?
  var a: String?
  var u: String?
  var t: String?
}

enum FlairSegment: Equatable, Hashable, Sendable {
  case text(String)
  case emoji(String)
}

enum FlairParser {
  private static let emojiTokenRegex = try? NSRegularExpression(pattern: ":([A-Za-z0-9_+-]+):")

  static func parse(_ raw: String?) -> [FlairSegment] {
    guard let raw, !raw.isEmpty else { return [] }
    guard let regex = emojiTokenRegex else {
      let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmed.isEmpty ? [] : [.text(trimmed)]
    }

    let ns = raw as NSString
    let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
    if matches.isEmpty {
      let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmed.isEmpty ? [] : [.text(trimmed)]
    }

    var segments: [FlairSegment] = []
    var cursor = 0
    for match in matches {
      if match.range.location > cursor {
        let prefix = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
          .trimmingCharacters(in: .whitespacesAndNewlines)
        if !prefix.isEmpty {
          segments.append(.text(prefix))
        }
      }
      let emojiName = ns.substring(with: match.range(at: 1))
      if !emojiName.isEmpty {
        segments.append(.emoji(emojiName))
      }
      cursor = match.range.location + match.range.length
    }

    if cursor < ns.length {
      let suffix = ns.substring(with: NSRange(location: cursor, length: ns.length - cursor))
        .trimmingCharacters(in: .whitespacesAndNewlines)
      if !suffix.isEmpty {
        segments.append(.text(suffix))
      }
    }

    return segments
  }

  static func emojiNames(in raw: String?) -> [String] {
    parse(raw).compactMap { segment in
      if case let .emoji(name) = segment {
        return name
      }
      return nil
    }
  }

  static func containsEmojiTokens(_ raw: String?) -> Bool {
    !emojiNames(in: raw).isEmpty
  }

  static func emojiURLs(in richtext: [FlairRichtext]?) -> [String: URL] {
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
