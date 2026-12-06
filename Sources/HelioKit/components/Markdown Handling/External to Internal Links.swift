import Foundation
import MarkdownUI

class MarkdownUtil {
  static func containsSpoiler(_ text: String) -> Bool {
    text.contains("&gt;!") && text.contains("!&lt;") ||
      text.contains(">!") && text.contains("!<")
  }

  private final class ParsedMarkdown {
    let content: MarkdownContent
    init(_ content: MarkdownContent) {
      self.content = content
    }
  }

  private static let parsed: NSCache<NSString, ParsedMarkdown> = {
    let cache = NSCache<NSString, ParsedMarkdown>()
    cache.countLimit = 2000
    return cache
  }()

  static func markdownContent(_ text: String, showSpoiler: Bool = false, mediaMetadata: [String: MediaMetadataItem?]? = nil) -> MarkdownContent {
    let mediaFingerprint = mediaMetadata.map { Self.mediaMetadataFingerprint($0) } ?? ""
    let key = "\(showSpoiler ? "s" : "h")|\(mediaFingerprint)|\(text)" as NSString
    if let cached = parsed.object(forKey: key) {
      return cached.content
    }
    let content = MarkdownContent(formatForMarkdown(text, showSpoiler: showSpoiler, mediaMetadata: mediaMetadata))
    parsed.setObject(ParsedMarkdown(content), forKey: key)
    return content
  }

  private static func mediaMetadataFingerprint(_ metadata: [String: MediaMetadataItem?]) -> String {
    metadata.keys.sorted().compactMap { key in
      guard case let .some(item?) = metadata[key] else { return nil }
      return "\(key)=\(item.e ?? "")|\(item.m ?? "")|\(item.s?.gif ?? "")|\(item.s?.u ?? "")|\(item.s?.mp4 ?? "")"
    }.joined(separator: ";")
  }

  private static func resolvedProcessingImageURL(id: String, mediaMetadata: [String: MediaMetadataItem?]?) -> String {
    if case let .some(item?) = mediaMetadata?[id] {
      if let gifURL = item.s?.gif?.escape, !gifURL.isEmpty {
        return gifURL
      }
      let isAnimated = item.e == "AnimatedImage" || item.m?.lowercased().contains("gif") == true || item.s?.mp4 != nil
      if isAnimated, let recovered = recoveredFailedGalleryImageURL(mediaID: id, itemMeta: item, thumbnail: nil) {
        return recovered.absoluteString
      }
      if let staticURL = item.s?.u?.escape, !staticURL.isEmpty {
        return staticURL
      }
      if let recovered = recoveredFailedGalleryImageURL(mediaID: id, itemMeta: item, thumbnail: nil) {
        return recovered.absoluteString
      }
      if let mime = item.m?.lowercased() {
        if mime.contains("png") {
          return "https://i.redd.it/\(id).png"
        }
        if mime.contains("gif") {
          return "https://i.redd.it/\(id).gif"
        }
        if mime.contains("webp") {
          return "https://i.redd.it/\(id).webp"
        }
      }
    }
    return "https://i.redd.it/\(id).jpeg"
  }

  private static func leadingColumnWidth(_ line: String) -> (columns: Int, rest: Substring) {
    var index = line.startIndex
    var column = 0
    while index < line.endIndex, line[index] == " " || line[index] == "\t" {
      column = line[index] == "\t" ? (column / 4 + 1) * 4 : column + 1
      index = line.index(after: index)
    }
    return (column, line[index...])
  }

  private static func listItemContentColumn(_ rest: Substring, baseColumn: Int) -> Int? {
    var index = rest.startIndex
    var column = baseColumn
    let digits = rest.prefix { ("0" ... "9").contains($0) }
    if digits.isEmpty {
      guard let first = rest.first, "-*+".contains(first) else { return nil }
      index = rest.index(after: index)
      column += 1
    } else {
      guard digits.count <= 9, digits.endIndex < rest.endIndex,
            rest[digits.endIndex] == "." || rest[digits.endIndex] == ")"
      else { return nil }
      index = rest.index(after: digits.endIndex)
      column += digits.count + 1
    }
    guard index < rest.endIndex, rest[index] == " " || rest[index] == "\t" else { return nil }
    let gapStart = column
    while index < rest.endIndex, rest[index] == " " || rest[index] == "\t" {
      column = rest[index] == "\t" ? (column / 4 + 1) * 4 : column + 1
      index = rest.index(after: index)
    }
    let gap = column - gapStart
    return gap <= 4 ? column : gapStart + 1
  }

  private static func rewriteProcessingImagePlaceholders(
    in text: String,
    mediaMetadata: [String: MediaMetadataItem?]?,
  ) -> String {
    guard text.contains("Processing img "),
          let regex = try? NSRegularExpression(pattern: #"\*Processing img ([A-Za-z0-9]+)\.\.\.\*"#)
    else {
      return text
    }
    let lines = text.components(separatedBy: "\n")
    var updatedLines: [String] = []
    updatedLines.reserveCapacity(lines.count)
    var previousLineWasBlank = true
    var inIndentedCodeBlock = false
    var listColumns: [Int] = []
    for line in lines {
      if line.allSatisfy(\.isWhitespace) {
        previousLineWasBlank = true
        updatedLines.append(line)
        continue
      }
      let (indent, rest) = leadingColumnWidth(line)
      while let last = listColumns.last, indent < last {
        listColumns.removeLast()
      }
      let containerColumn = listColumns.last ?? 0
      if indent >= containerColumn + 4, previousLineWasBlank || inIndentedCodeBlock {
        inIndentedCodeBlock = true
        previousLineWasBlank = false
        updatedLines.append(line)
        continue
      }
      inIndentedCodeBlock = false
      previousLineWasBlank = false
      if let contentCol = listItemContentColumn(rest, baseColumn: indent) {
        listColumns.append(contentCol)
      }
      let nsLine = line as NSString
      let matches = regex.matches(in: line, range: NSRange(location: 0, length: nsLine.length))
      if matches.isEmpty {
        updatedLines.append(line)
      } else {
        let mutable = NSMutableString(string: line)
        for match in matches.reversed() {
          let imageID = nsLine.substring(with: match.range(at: 1))
          let resolvedURL = resolvedProcessingImageURL(id: imageID, mediaMetadata: mediaMetadata)
          mutable.replaceCharacters(in: match.range, with: "![image](\(resolvedURL))")
        }
        updatedLines.append(mutable as String)
      }
    }
    return updatedLines.joined(separator: "\n")
  }

  static func formatForMarkdown(_ text: String, showSpoiler: Bool = false, mediaMetadata: [String: MediaMetadataItem?]? = nil) -> String {
    let masked = MarkdownCodeMask.mask(text)
    var processedText = masked.text

    processedText = processedText.replacingOccurrences(
      of: #"([[(\w\])\/.:*]+])\((https?:\/\/)([^\s\x{F0000}-\x{FFFFD}]+?|)(?:)\)"#,
      with: "$1(helioapp://$3)",
      options: .regularExpression,
    )

    processedText = processedText.replacingOccurrences(
      of: #"\b(?<![\[(])(https?:\/\/)([^\s()\[\]<>?#\x{F0000}-\x{FFFFD}]*\.(?:png|jpe?g|gif|bmp|tiff|webp|svgz?|ico)(?:[?#][^\s()\[\]<>\x{F0000}-\x{FFFFD}]*)?)(?!\])\b"#,
      with: "[![$0]($0)](helioapp://$2)",
      options: .regularExpression,
    )

    processedText = processedText.replacingOccurrences(
      of: "\\b(?<!\\[|\\()(https?://)([^\\s\\x{F0000}-\\x{FFFFD}]+)(?!\\]|\\))\\b",
      with: "[$0](helioapp://$2)",
      options: .regularExpression,
    )

    processedText = processedText.replacingOccurrences(
      of: "(?<!\\S)(/?u/\\w+)\\b",
      with: "[$1](helioapp://$1)",
      options: [.regularExpression, .caseInsensitive],
    )

    processedText = processedText.replacingOccurrences(
      of: "(?<!\\S)(/?r/\\w+)\\b",
      with: "[$1](helioapp://$1)",
      options: [.regularExpression, .caseInsensitive],
    )

    processedText = processedText.replacingOccurrences(
      of: "&amp;#x200B;|&amp;nbsp;",
      with: " ",
      options: [.regularExpression, .caseInsensitive],
    )

    processedText = processedText.replacingOccurrences(
      of: "&gt;",
      with: ">",
    )

    processedText = processedText.replacingOccurrences(
      of: "&lt;",
      with: "<",
    )

    processedText = processedText.replacingOccurrences(
      of: "&Hat;",
      with: "^",
    )

    processedText = processedText.replacingOccurrences(
      of: #"!\[gif\]\(giphy\|([A-Za-z0-9]+)(?:\|[A-Za-z0-9_]+)?\)"#,
      with: "![gif](https://i.giphy.com/media/$1/giphy.gif)",
      options: .regularExpression,
    )

    processedText = rewriteProcessingImagePlaceholders(in: processedText, mediaMetadata: mediaMetadata)

    if containsSpoiler(processedText) {
      if showSpoiler {
        processedText = processedText.replacingOccurrences(
          of: ">!",
          with: "",
        )

        processedText = processedText.replacingOccurrences(
          of: "!<",
          with: "",
        )
      } else {
        processedText = processedText.replacingOccurrences(
          of: ">!(.*?)!<",
          with: "■",
          options: .regularExpression,
        )
      }
    }

    return masked.mask.restore(processedText)
  }
}
