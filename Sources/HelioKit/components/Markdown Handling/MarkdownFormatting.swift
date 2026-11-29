import Foundation

enum MarkdownFormat: String, CaseIterable, Identifiable {
  case bold, italic, strikethrough, superscript, code, spoiler, link, quote, bulletList, numberedList, heading, codeBlock

  var id: Self {
    self
  }

  var label: String {
    switch self {
    case .bold: String(localized: "Bold")
    case .italic: String(localized: "Italic")
    case .strikethrough: String(localized: "Strikethrough")
    case .superscript: String(localized: "Superscript")
    case .code: String(localized: "Code")
    case .spoiler: String(localized: "Spoiler")
    case .link: String(localized: "Link")
    case .quote: String(localized: "Quote")
    case .bulletList: String(localized: "Bulleted List")
    case .numberedList: String(localized: "Numbered List")
    case .heading: String(localized: "Heading")
    case .codeBlock: String(localized: "Code Block")
    }
  }

  var systemImage: String {
    switch self {
    case .bold: "bold"
    case .italic: "italic"
    case .strikethrough: "strikethrough"
    case .superscript: "textformat.superscript"
    case .code: "chevron.left.forwardslash.chevron.right"
    case .spoiler: "eye.slash"
    case .link: "link"
    case .quote: "text.quote"
    case .bulletList: "list.bullet"
    case .numberedList: "list.number"
    case .heading: "textformat.size.larger"
    case .codeBlock: "curlybraces"
    }
  }

  private struct Wrapper {
    let prefix: String
    let suffix: String
    let placeholder: String
  }

  private var wrapper: Wrapper? {
    switch self {
    case .bold: Wrapper(prefix: "**", suffix: "**", placeholder: String(localized: "bold text"))
    case .italic: Wrapper(prefix: "*", suffix: "*", placeholder: String(localized: "italic text"))
    case .strikethrough: Wrapper(prefix: "~~", suffix: "~~", placeholder: String(localized: "struck text"))
    case .superscript: Wrapper(prefix: "^(", suffix: ")", placeholder: String(localized: "superscript"))
    case .code: Wrapper(prefix: "`", suffix: "`", placeholder: String(localized: "code"))
    case .spoiler: Wrapper(prefix: ">!", suffix: "!<", placeholder: String(localized: "spoiler"))
    case .link: Wrapper(prefix: "[", suffix: "](https://)", placeholder: String(localized: "link text"))
    case .codeBlock: Wrapper(prefix: "```\n", suffix: "\n```", placeholder: String(localized: "code"))
    case .quote, .bulletList, .numberedList, .heading: nil
    }
  }

  private func linePrefix(_ index: Int) -> String {
    switch self {
    case .quote: "> "
    case .bulletList: "- "
    case .numberedList: "\(index + 1). "
    case .heading: "## "
    default: ""
    }
  }

  func apply(to text: String, selection: Range<Int>) -> (text: String, selection: Range<Int>) {
    let characters = Array(text)
    let lower = min(max(selection.lowerBound, 0), characters.count)
    let upper = min(max(selection.upperBound, lower), characters.count)

    if let wrapper {
      let selected = String(characters[lower ..< upper])
      let inner = selected.isEmpty ? wrapper.placeholder : selected
      let isBlock = self == .codeBlock
      let leading = isBlock && lower > 0 && characters[lower - 1] != "\n" ? "\n" : ""
      let trailing = isBlock && upper < characters.count && characters[upper] != "\n" ? "\n" : ""
      let replaced = String(characters[..<lower]) + leading + wrapper.prefix + inner + wrapper.suffix + trailing + String(characters[upper...])
      let start = lower + leading.count + wrapper.prefix.count
      return (replaced, start ..< start + inner.count)
    }

    var lineStart = lower
    while lineStart > 0, characters[lineStart - 1] != "\n" {
      lineStart -= 1
    }
    var lineEnd = upper > lower && characters[upper - 1] == "\n" ? upper - 1 : upper
    while lineEnd < characters.count, characters[lineEnd] != "\n" {
      lineEnd += 1
    }
    let lines = String(characters[lineStart ..< lineEnd]).split(separator: "\n", omittingEmptySubsequences: false)
    let prefixed = lines.enumerated().map { linePrefix($0.offset) + $0.element }.joined(separator: "\n")
    let replaced = String(characters[..<lineStart]) + prefixed + String(characters[lineEnd...])
    let end = lineStart + prefixed.count
    return (replaced, end ..< end)
  }
}
