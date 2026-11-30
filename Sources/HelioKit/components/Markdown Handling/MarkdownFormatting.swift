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

  fileprivate struct Wrapper {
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

  private static func codeWrapper(for inner: String, block: Bool, placeholder: String) -> Wrapper {
    var longest = 0
    var run = 0
    for character in inner {
      run = character == "`" ? run + 1 : 0
      longest = max(longest, run)
    }
    if block {
      let fence = String(repeating: "`", count: max(3, longest + 1))
      return Wrapper(prefix: fence + "\n", suffix: "\n" + fence, placeholder: placeholder)
    }
    let ticks = String(repeating: "`", count: longest + 1)
    let pad = inner.hasPrefix("`") || inner.hasSuffix("`") ? " " : ""
    return Wrapper(prefix: ticks + pad, suffix: pad + ticks, placeholder: placeholder)
  }

  func apply(to text: String, selection: Range<Int>) -> (text: String, selection: Range<Int>) {
    let characters = Array(text)
    let lower = min(max(selection.lowerBound, 0), characters.count)
    let upper = min(max(selection.upperBound, lower), characters.count)

    if let wrapper, self != .codeBlock, characters[lower ..< upper].contains(where: \.isNewline) {
      var wrapped = ""
      var line = ""
      func flush() {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
          wrapped += line
        } else {
          let leading = line.prefix { $0.isWhitespace }
          let trailing = String(line.reversed().prefix { $0.isWhitespace }.reversed())
          let lineWrapper = self == .code ? Self.codeWrapper(for: trimmed, block: false, placeholder: wrapper.placeholder) : wrapper
          wrapped += leading + lineWrapper.prefix + trimmed + lineWrapper.suffix + trailing
        }
        line = ""
      }
      for character in characters[lower ..< upper] {
        if character.isNewline {
          flush()
          wrapped.append(character)
        } else {
          line.append(character)
        }
      }
      flush()
      let replaced = String(characters[..<lower]) + wrapped + String(characters[upper...])
      return (replaced, lower ..< lower + wrapped.count)
    }

    if var wrapper {
      let isBlock = self == .codeBlock
      var core = characters[lower ..< upper]
      var leadingSpace = ""
      var trailingSpace = ""
      if !isBlock {
        while let first = core.first, first.isWhitespace {
          leadingSpace.append(first)
          core = core.dropFirst()
        }
        while let last = core.last, last.isWhitespace {
          trailingSpace.insert(last, at: trailingSpace.startIndex)
          core = core.dropLast()
        }
      }
      let inner = core.isEmpty ? wrapper.placeholder : String(core)
      if self == .code || isBlock {
        wrapper = Self.codeWrapper(for: inner, block: isBlock, placeholder: wrapper.placeholder)
      }
      let leading = isBlock && lower > 0 && !characters[lower - 1].isNewline ? "\n" : ""
      let trailing = isBlock && upper < characters.count && !characters[upper].isNewline ? "\n" : ""
      let replaced = String(characters[..<lower]) + leading + leadingSpace + wrapper.prefix + inner + wrapper.suffix + trailingSpace + trailing + String(characters[upper...])
      let start = lower + leading.count + leadingSpace.count + wrapper.prefix.count
      return (replaced, start ..< start + inner.count)
    }

    var lineStart = lower
    while lineStart > 0, !characters[lineStart - 1].isNewline {
      lineStart -= 1
    }
    var lineEnd = upper > lower && characters[upper - 1].isNewline ? upper - 1 : upper
    while lineEnd < characters.count, !characters[lineEnd].isNewline {
      lineEnd += 1
    }
    var prefixed = ""
    var lineIndex = 0
    var atLineStart = true
    for character in characters[lineStart ..< lineEnd] {
      if atLineStart {
        prefixed += linePrefix(lineIndex)
        lineIndex += 1
        atLineStart = false
      }
      prefixed.append(character)
      if character.isNewline {
        atLineStart = true
      }
    }
    if atLineStart {
      prefixed += linePrefix(lineIndex)
    }
    let replaced = String(characters[..<lineStart]) + prefixed + String(characters[lineEnd...])
    let end = lineStart + prefixed.count
    return (replaced, end ..< end)
  }
}
