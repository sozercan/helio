import Foundation

class MarkdownUtil {
  static func replaceSpoilers(in text: String, showSpoiler: Bool) -> String {
    text.replacingOccurrences(
      of: #"(?s)(?:>|&gt;)!((?:(?!\n[ \t]*\n).)*?)!(?:<|&lt;)"#,
      with: showSpoiler ? "$1" : "■",
      options: .regularExpression,
    )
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

  private static func rewriteProcessingImagePlaceholders(
    in text: String,
    mediaMetadata: [String: MediaMetadataItem?]?,
  ) -> String {
    guard text.contains("Processing img "),
          let regex = try? NSRegularExpression(pattern: #"\*Processing img ([A-Za-z0-9]+)\.\.\.\*"#)
    else {
      return text
    }
    let nsText = text as NSString
    let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
    guard !matches.isEmpty else { return text }
    let mutable = NSMutableString(string: text)
    for match in matches.reversed() {
      let imageID = nsText.substring(with: match.range(at: 1))
      let resolvedURL = resolvedProcessingImageURL(id: imageID, mediaMetadata: mediaMetadata)
      mutable.replaceCharacters(in: match.range, with: "![image](\(resolvedURL))")
    }
    return mutable as String
  }

  static func formatForMarkdown(_ text: String, showSpoiler: Bool = false, mediaMetadata: [String: MediaMetadataItem?]? = nil) -> String {
    guard text.utf8.contains(where: {
      $0 == UInt8(ascii: "/") || $0 == UInt8(ascii: "&") || $0 == UInt8(ascii: "!")
        || $0 == UInt8(ascii: "*") || $0 == UInt8(ascii: "[")
    }) else { return text }

    let masked = MarkdownCodeMask.mask(text)
    var processedText = masked.text

    var links = MarkdownCodeMask()
    processedText = links.maskLinks(in: processedText)

    processedText = processedText.replacingOccurrences(
      of: #"\b(?<![\[(])(https?:\/\/)([^\s()\[\]<>?#\x{F0000}-\x{FFFFD}]*\.(?:png|jpe?g|gif|bmp|tiff|webp|svgz?|ico)(?:[?#][^\s()\[\]<>\x{F0000}-\x{FFFFD}]*)?)(?!\])\b"#,
      with: "[![$0]($0)]($0)",
      options: .regularExpression,
    )
    processedText = links.maskLinks(in: processedText)

    processedText = processedText.replacingOccurrences(
      of: "\\b(?<!\\[|\\()(https?://)([^\\s|<>\\x{F0000}-\\x{FFFFD}]+)(?!\\]|\\))\\b",
      with: "[$0]($0)",
      options: .regularExpression,
    )

    processedText = processedText.replacingOccurrences(
      of: "(?<!\\S)(/?u/[\\w-]+)",
      with: "[$1](helioapp://$1)",
      options: [.regularExpression, .caseInsensitive],
    )

    processedText = processedText.replacingOccurrences(
      of: "(?<!\\S)(/?r/\\w+)\\b",
      with: "[$1](helioapp://$1)",
      options: [.regularExpression, .caseInsensitive],
    )
    processedText = links.restore(processedText)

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

    if processedText.contains(">!"), processedText.contains("!<") {
      processedText = replaceSpoilers(in: processedText, showSpoiler: showSpoiler)
    }

    var restored = masked.mask.restore(processedText)
    if restored.contains("Processing img ") {
      let codeMasked = MarkdownCodeMask.mask(restored, maskIndentedCode: true)
      restored = codeMasked.mask.restore(
        rewriteProcessingImagePlaceholders(in: codeMasked.text, mediaMetadata: mediaMetadata),
      )
    }
    return restored
  }
}
