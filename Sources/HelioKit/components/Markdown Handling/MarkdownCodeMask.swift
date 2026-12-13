import Foundation

struct MarkdownCodeMask {
  private static let firstPlaceholder: UInt32 = 0xF0000
  private static let lastPlaceholder: UInt32 = 0xFFFFD

  private(set) var code: [String] = []
  private var placeholders: [UInt32: Int] = [:]
  private var reserved: Set<UInt32> = []
  private var nextPlaceholder = firstPlaceholder

  static func mask(_ text: String, maskIndentedCode: Bool = false) -> (text: String, mask: MarkdownCodeMask) {
    var mask = MarkdownCodeMask()
    guard maskIndentedCode || text.contains("`") || text.contains("~") else { return (text, mask) }
    mask.reserved = Set(text.unicodeScalars.lazy.map(\.value).filter { $0 >= firstPlaceholder })
    return (mask.maskBlocks(text, maskIndentedCode: maskIndentedCode), mask)
  }

  private static let inlineLink = try? NSRegularExpression(
    pattern: #"!?\[(?:[^\[\]]|\[[^\[\]]*\])*\]\((?:[^()\s]|\([^()\s]*\))*(?:\s+"[^"\n]*")?\)"#,
  )

  mutating func maskLinks(in text: String) -> String {
    guard text.contains("]("), let regex = Self.inlineLink else { return text }
    reserved.formUnion(text.unicodeScalars.lazy.map(\.value).filter { $0 >= Self.firstPlaceholder })
    let nsText = text as NSString
    let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
    guard !matches.isEmpty else { return text }
    var result = ""
    var cursor = 0
    for match in matches {
      result += nsText.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
      result += token(for: nsText.substring(with: match.range))
      cursor = match.range.location + match.range.length
    }
    result += nsText.substring(from: cursor)
    return result
  }

  func restore(_ text: String) -> String {
    guard !code.isEmpty else { return text }
    var restored = ""
    for scalar in text.unicodeScalars {
      if let index = placeholders[scalar.value] {
        restored += code[index]
      } else {
        restored.unicodeScalars.append(scalar)
      }
    }
    return restored
  }

  private mutating func token(for literal: String) -> String {
    while reserved.contains(nextPlaceholder) {
      nextPlaceholder += 1
    }
    guard nextPlaceholder <= Self.lastPlaceholder, let scalar = Unicode.Scalar(nextPlaceholder) else { return literal }
    placeholders[nextPlaceholder] = code.count
    code.append(literal)
    nextPlaceholder += 1
    return String(Character(scalar))
  }

  private struct Fence {
    let marker: Character
    let length: Int
    let quoteDepth: Int
    let contentOffset: Int
  }

  private struct LinePrefix {
    var quoteDepth = 0
    var base = 0
    var indent = 0
    var listItem = false
    var gap = 0
    var column = 0
    var rest: Substring

    var isBlank: Bool {
      rest.allSatisfy(\.isWhitespace)
    }

    var contentColumn: Int {
      gap <= 4 ? column : column - gap + 1
    }

    var offset: Int {
      column - base
    }
  }

  private struct ListContext {
    var quoteDepth = 0
    var columns: [Int] = []

    mutating func update(with line: LinePrefix) {
      if line.quoteDepth != quoteDepth {
        quoteDepth = line.quoteDepth
        columns = []
      }
      guard line.listItem || !line.isBlank else { return }
      while let last = columns.last, last > line.indent {
        columns.removeLast()
      }
    }
  }

  private static func isIndentedCodeLine(_ linePrefix: LinePrefix, container: Int, canStart: Bool, inBlock: Bool) -> Bool {
    if linePrefix.indent - container >= 4, canStart || inBlock {
      return true
    }
    if linePrefix.listItem {
      return linePrefix.gap >= 5
    }
    return false
  }

  private mutating func maskBlocks(_ text: String, maskIndentedCode: Bool) -> String {
    var output: [String] = []
    var prose: [String] = []
    var block: [String] = []
    var fence: Fence?
    var lists = ListContext()
    var canStartIndentedCode = true
    var inIndentedCode = false
    var previousQuoteDepth: Int?

    func flushProse() {
      guard !prose.isEmpty else { return }
      output.append(maskSpans(prose))
      prose = []
    }

    for line in text.components(separatedBy: "\n") {
      if let open = fence {
        if Self.continues(line, open) {
          block.append(line)
          if Self.closes(line, open) {
            output.append(token(for: block.joined(separator: "\n")))
            block = []
            fence = nil
            canStartIndentedCode = true
            inIndentedCode = false
          }
          continue
        }
        output.append(token(for: block.joined(separator: "\n")))
        block = []
        fence = nil
        canStartIndentedCode = true
        inIndentedCode = false
      }
      let linePrefix = Self.prefix(of: line)
      if linePrefix.quoteDepth != previousQuoteDepth {
        canStartIndentedCode = true
        inIndentedCode = false
        previousQuoteDepth = linePrefix.quoteDepth
      }
      lists.update(with: linePrefix)
      let container = lists.columns.last ?? linePrefix.base
      if let open = Self.opening(linePrefix, container: container) {
        flushProse()
        fence = open
        block = [line]
        canStartIndentedCode = true
        inIndentedCode = false
        if linePrefix.listItem {
          lists.columns.append(linePrefix.contentColumn)
        }
      } else if linePrefix.isBlank {
        prose.append(line)
        canStartIndentedCode = true
        if linePrefix.listItem, linePrefix.indent - container < 4 {
          lists.columns.append(linePrefix.contentColumn)
        }
      } else if maskIndentedCode, Self.isIndentedCodeLine(linePrefix, container: container, canStart: canStartIndentedCode, inBlock: inIndentedCode) {
        flushProse()
        output.append(token(for: line))
        inIndentedCode = true
        canStartIndentedCode = false
        if linePrefix.listItem, linePrefix.indent - container < 4 {
          lists.columns.append(linePrefix.contentColumn)
        }
      } else {
        inIndentedCode = false
        canStartIndentedCode = Self.endsParagraph(linePrefix.rest)
        prose.append(line)
        if linePrefix.listItem {
          lists.columns.append(linePrefix.contentColumn)
        }
      }
    }
    if !block.isEmpty {
      output.append(token(for: block.joined(separator: "\n")))
    }
    flushProse()
    return output.joined(separator: "\n")
  }

  private static func isIndent(_ char: Character) -> Bool {
    char == " " || char == "\t"
  }

  private static func prefix(of line: String, quotes maxQuotes: Int = .max, lists: Bool = true) -> LinePrefix {
    var index = line.startIndex
    var column = 0
    func advance() {
      column = line[index] == "\t" ? (column / 4 + 1) * 4 : column + 1
      index = line.index(after: index)
    }
    func skipIndent() -> Int {
      let start = column
      while index < line.endIndex, isIndent(line[index]) {
        advance()
      }
      return column - start
    }

    var result = LinePrefix(rest: line[...])
    while result.quoteDepth < maxQuotes {
      let saved = (index, column)
      guard skipIndent() <= 3, index < line.endIndex, line[index] == ">" else {
        (index, column) = saved
        break
      }
      advance()
      result.quoteDepth += 1
      if index < line.endIndex, line[index] == " " {
        advance()
      }
    }
    result.base = column
    _ = skipIndent()
    result.indent = column
    if lists, let markerEnd = listMarkerEnd(line[index...]) {
      while index < markerEnd {
        advance()
      }
      result.listItem = true
      result.gap = skipIndent()
    }
    result.column = column
    result.rest = line[index...]
    return result
  }

  private static func listMarkerEnd(_ text: Substring) -> String.Index? {
    let digits = text.prefix { ("0" ... "9").contains($0) }
    var end = text.startIndex
    if digits.isEmpty {
      guard let first = text.first, "-*+".contains(first) else { return nil }
      end = text.index(after: end)
    } else {
      guard digits.count <= 9, digits.endIndex < text.endIndex, text[digits.endIndex] == "." || text[digits.endIndex] == ")" else { return nil }
      end = text.index(after: digits.endIndex)
    }
    guard end < text.endIndex, isIndent(text[end]) else { return nil }
    return end
  }

  private static func fenceRun(_ text: Substring) -> (marker: Character, length: Int)? {
    guard let marker = text.first, marker == "`" || marker == "~" else { return nil }
    let length = text.prefix { $0 == marker }.count
    return length >= 3 ? (marker, length) : nil
  }

  private static func opening(_ line: LinePrefix, container: Int) -> Fence? {
    guard let run = fenceRun(line.rest) else { return nil }
    if run.marker == "`", line.rest.dropFirst(run.length).contains("`") {
      return nil
    }
    if line.listItem {
      guard line.gap <= 4 else { return nil }
      return Fence(marker: run.marker, length: run.length, quoteDepth: line.quoteDepth, contentOffset: line.offset)
    }
    guard (0 ... 3).contains(line.column - container) else { return nil }
    return Fence(marker: run.marker, length: run.length, quoteDepth: line.quoteDepth, contentOffset: container - line.base)
  }

  private static func content(of line: String, in open: Fence) -> LinePrefix? {
    let linePrefix = prefix(of: line, quotes: open.quoteDepth, lists: false)
    return linePrefix.quoteDepth == open.quoteDepth ? linePrefix : nil
  }

  private static func continues(_ line: String, _ open: Fence) -> Bool {
    guard let content = content(of: line, in: open) else { return false }
    return content.isBlank || content.offset >= open.contentOffset
  }

  private static func closes(_ line: String, _ open: Fence) -> Bool {
    guard let content = content(of: line, in: open), content.offset - open.contentOffset <= 3, let run = fenceRun(content.rest) else { return false }
    return run.marker == open.marker && run.length >= open.length && content.rest.dropFirst(run.length).allSatisfy(\.isWhitespace)
  }

  private static func endsParagraph(_ rest: Substring) -> Bool {
    if rest.allSatisfy(\.isWhitespace) {
      return true
    }
    let hashes = rest.prefix { $0 == "#" }.count
    if (1 ... 6).contains(hashes), rest.dropFirst(hashes).first.map(\.isWhitespace) ?? true {
      return true
    }
    let marks = rest.filter { !$0.isWhitespace }
    guard let mark = marks.first, marks.allSatisfy({ $0 == mark }) else { return false }
    return mark == "=" || mark == "-" || ((mark == "*" || mark == "_") && marks.count >= 3)
  }

  private mutating func maskSpans(_ lines: [String]) -> String {
    var output: [String] = []
    var paragraph: [String] = []
    var previousDepth: Int?
    for line in lines {
      let linePrefix = Self.prefix(of: line)
      let standalone = Self.endsParagraph(linePrefix.rest)
      if standalone || linePrefix.listItem || linePrefix.quoteDepth != previousDepth {
        flush(&paragraph, into: &output)
      }
      paragraph.append(line)
      previousDepth = linePrefix.quoteDepth
      if standalone {
        flush(&paragraph, into: &output)
      }
    }
    flush(&paragraph, into: &output)
    return output.joined(separator: "\n")
  }

  private mutating func flush(_ paragraph: inout [String], into output: inout [String]) {
    guard !paragraph.isEmpty else { return }
    output.append(maskInline(paragraph.joined(separator: "\n")))
    paragraph = []
  }

  private mutating func maskInline(_ text: String) -> String {
    guard text.contains("`") else { return text }
    let chars = Array(text)
    var runEnds: [Int: [Int]] = [:]
    var scan = 0
    while scan < chars.count {
      if chars[scan] == "`" {
        let end = Self.runEnd(chars, from: scan)
        runEnds[end - scan, default: []].append(end)
        scan = end
      } else {
        scan += 1
      }
    }
    var cursors: [Int: Int] = [:]
    func closer(length: Int, after start: Int) -> Int? {
      guard let ends = runEnds[length] else { return nil }
      var cursor = cursors[length, default: 0]
      while cursor < ends.count, ends[cursor] - length < start {
        cursor += 1
      }
      cursors[length] = cursor
      return cursor < ends.count ? ends[cursor] : nil
    }

    var result = ""
    var index = 0
    while index < chars.count {
      let char = chars[index]
      if char == "\\", index + 1 < chars.count {
        result.append(char)
        result.append(chars[index + 1])
        index += 2
        continue
      }
      guard char == "`" else {
        result.append(char)
        index += 1
        continue
      }
      let runEnd = Self.runEnd(chars, from: index)
      if let close = closer(length: runEnd - index, after: runEnd) {
        result += token(for: String(chars[index ..< close]))
        index = close
      } else {
        result += String(chars[index ..< runEnd])
        index = runEnd
      }
    }
    return result
  }

  private static func runEnd(_ chars: [Character], from start: Int) -> Int {
    var end = start
    while end < chars.count, chars[end] == "`" {
      end += 1
    }
    return end
  }
}
