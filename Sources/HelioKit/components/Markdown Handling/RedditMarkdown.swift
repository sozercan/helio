import Foundation
import MarkdownUI

struct RedditMarkdown: Hashable, Codable, ExpressibleByStringLiteral {
  let source: String

  init(_ source: String) {
    self.source = source
  }

  init(stringLiteral source: String) {
    self.source = source
  }

  init(from decoder: Decoder) throws {
    source = try decoder.singleValueContainer().decode(String.self)
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(source)
  }

  var isEmpty: Bool {
    source.isEmpty
  }

  var hasSpoiler: Bool {
    source.contains("&gt;!") && source.contains("!&lt;") || source.contains(">!") && source.contains("!<")
  }

  var excerpt: String {
    guard hasSpoiler else { return source }
    let masked = MarkdownCodeMask.mask(source)
    return masked.mask.restore(MarkdownUtil.replaceSpoilers(in: masked.text, showSpoiler: false))
  }

  var inlineExcerpt: AttributedString {
    excerpt.md()
  }

  var inline: AttributedString {
    source.md()
  }

  var plainText: String {
    MarkdownContent(MarkdownUtil.formatForMarkdown(source, showSpoiler: true)).renderPlainText().trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private final class Parsed {
    let content: MarkdownContent
    init(_ content: MarkdownContent) {
      self.content = content
    }
  }

  private static let parsed: NSCache<NSString, Parsed> = {
    let cache = NSCache<NSString, Parsed>()
    cache.countLimit = 2000
    return cache
  }()

  @discardableResult
  func content(showSpoiler: Bool = false, mediaMetadata: [String: MediaMetadataItem?]? = nil) -> MarkdownContent {
    let mediaFingerprint = mediaMetadata.map { Self.mediaMetadataFingerprint($0) } ?? ""
    let key = "\(showSpoiler ? "s" : "h")|\(mediaFingerprint)|\(source)" as NSString
    if let cached = Self.parsed.object(forKey: key) {
      return cached.content
    }
    let content = MarkdownContent(MarkdownUtil.formatForMarkdown(source, showSpoiler: showSpoiler, mediaMetadata: mediaMetadata))
    Self.parsed.setObject(Parsed(content), forKey: key)
    return content
  }

  private static func mediaMetadataFingerprint(_ metadata: [String: MediaMetadataItem?]) -> String {
    metadata.keys.sorted().compactMap { key in
      guard case let .some(item?) = metadata[key] else { return nil }
      return "\(key)=\(item.e ?? "")|\(item.m ?? "")|\(item.s?.gif ?? "")|\(item.s?.u ?? "")|\(item.s?.mp4 ?? "")"
    }.joined(separator: ";")
  }
}
