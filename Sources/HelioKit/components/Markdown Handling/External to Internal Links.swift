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

  static func markdownContent(_ text: String, showSpoiler: Bool = false) -> MarkdownContent {
    let key = "\(showSpoiler ? "s" : "h")\(text)" as NSString
    if let cached = parsed.object(forKey: key) {
      return cached.content
    }
    let content = MarkdownContent(formatForMarkdown(text, showSpoiler: showSpoiler))
    parsed.setObject(ParsedMarkdown(content), forKey: key)
    return content
  }

  static func formatForMarkdown(_ text: String, showSpoiler: Bool = false) -> String {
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

    processedText = processedText.replacingOccurrences(
      of: #"\*Processing img ([A-Za-z0-9]+)\.\.\.\*"#,
      with: "![image](https://i.redd.it/$1.jpeg)",
      options: .regularExpression,
    )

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
