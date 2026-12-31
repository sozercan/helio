import Foundation

package enum MarkdownText {
  private static func replaceSpoilers(in text: String, showSpoiler: Bool) -> String {
    text.replacingOccurrences(
      of: #"(?s)(?:>|&gt;)!((?:(?!\n[ \t]*\n).)*?)!(?:<|&lt;)"#,
      with: showSpoiler ? "$1" : "■",
      options: .regularExpression,
    )
  }

  package static func hidingSpoilers(in source: String) -> String {
    let masked = MarkdownCodeMask.mask(source)
    return masked.mask.restore(replaceSpoilers(in: masked.text, showSpoiler: false))
  }

  package static func formatForMarkdown(_ text: String, showSpoiler: Bool = false, rewriteImages: (String) -> String = { $0 }) -> String {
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
      restored = codeMasked.mask.restore(rewriteImages(codeMasked.text))
    }
    return restored
  }
}
