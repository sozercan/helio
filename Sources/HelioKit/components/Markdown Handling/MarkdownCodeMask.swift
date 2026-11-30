import Foundation

struct MarkdownCodeMask {
  private static let base: UInt32 = 0xF0000
  private static let capacity = 0xFFFE

  private(set) var code: [String] = []

  static func mask(_ text: String) -> (text: String, mask: MarkdownCodeMask) {
    var mask = MarkdownCodeMask()
    guard text.contains("`") || text.contains("~"),
          !text.unicodeScalars.contains(where: { $0.value >= base })
    else { return (text, mask) }
    return (mask.maskBlocks(text), mask)
  }

  func restore(_ text: String) -> String {
    guard !code.isEmpty else { return text }
    var restored = ""
    for scalar in text.unicodeScalars {
      let offset = Int(scalar.value) - Int(Self.base)
      if offset >= 0, offset < code.count {
        restored += code[offset]
      } else {
        restored.unicodeScalars.append(scalar)
      }
    }
    return restored
  }

  private mutating func token(for literal: String) -> String {
    guard code.count < Self.capacity, let scalar = Unicode.Scalar(Self.base + UInt32(code.count)) else { return literal }
    code.append(literal)
    return String(Character(scalar))
  }

  private struct Fence {
    let marker: Character
    let length: Int
    let quoteDepth: Int
    let contentColumn: Int?
  }

  private struct LinePrefix {
    let quoteDepth: Int
    let listItem: Bool
    let column: Int
    let rest: Substring
  }

  private mutating func maskBlocks(_ text: String) -> String {
    var output: [String] = []
    var prose: [String] = []
    var block: [String] = []
    var fence: Fence?

    for line in text.components(separatedBy: "\n") {
      if let open = fence {
        if Self.continues(line, open) {
          block.append(line)
          if Self.closes(line, open) {
            output.append(token(for: block.joined(separator: "\n")))
            block = []
            fence = nil
          }
          continue
        }
        output.append(token(for: block.joined(separator: "\n")))
        block = []
        fence = nil
      }
      if let open = Self.opening(line) {
        if !prose.isEmpty {
          output.append(maskSpans(prose))
          prose = []
        }
        fence = open
        block = [line]
      } else {
        prose.append(line)
      }
    }
    if !block.isEmpty {
      output.append(token(for: block.joined(separator: "\n")))
    }
    if !prose.isEmpty {
      output.append(maskSpans(prose))
    }
    return output.joined(separator: "\n")
  }

  private static func isIndent(_ char: Character) -> Bool {
    char == " " || char == "\t"
  }

  private static func prefix(of line: String) -> LinePrefix {
    var rest = line.drop(while: isIndent)
    var depth = 0
    while rest.first == ">" {
      depth += 1
      rest = rest.dropFirst().drop(while: isIndent)
    }
    let afterMarker = droppingListMarker(rest)
    if let afterMarker {
      rest = afterMarker.drop(while: isIndent)
    }
    return LinePrefix(quoteDepth: depth, listItem: afterMarker != nil, column: line.distance(from: line.startIndex, to: rest.startIndex), rest: rest)
  }

  private static func droppingListMarker(_ text: Substring) -> Substring? {
    var marker = text.prefix { ("0" ... "9").contains($0) }
    if marker.isEmpty {
      marker = text.prefix(1)
      guard let first = marker.first, "-*+".contains(first) else { return nil }
    } else {
      guard marker.count <= 9, let delimiter = text.dropFirst(marker.count).first, delimiter == "." || delimiter == ")" else { return nil }
      marker = text.prefix(marker.count + 1)
    }
    let after = text.dropFirst(marker.count)
    guard let next = after.first, isIndent(next) else { return nil }
    return after
  }

  private static func fenceRun(_ text: Substring) -> (marker: Character, length: Int)? {
    guard let marker = text.first, marker == "`" || marker == "~" else { return nil }
    let length = text.prefix { $0 == marker }.count
    return length >= 3 ? (marker, length) : nil
  }

  private static func opening(_ line: String) -> Fence? {
    let linePrefix = prefix(of: line)
    guard let run = fenceRun(linePrefix.rest) else { return nil }
    if run.marker == "`", linePrefix.rest.dropFirst(run.length).contains("`") {
      return nil
    }
    return Fence(marker: run.marker, length: run.length, quoteDepth: linePrefix.quoteDepth, contentColumn: linePrefix.listItem ? linePrefix.column : nil)
  }

  private static func droppingQuotes(_ line: String, depth: Int) -> Substring? {
    var rest = line[...]
    for _ in 0 ..< depth {
      rest = rest.drop(while: isIndent)
      guard rest.first == ">" else { return nil }
      rest = rest.dropFirst()
    }
    return rest
  }

  private static func continues(_ line: String, _ open: Fence) -> Bool {
    guard let rest = droppingQuotes(line, depth: open.quoteDepth) else { return false }
    guard let column = open.contentColumn else { return true }
    let content = rest.drop(while: isIndent)
    return content.allSatisfy(\.isWhitespace) || line.distance(from: line.startIndex, to: content.startIndex) >= column
  }

  private static func closes(_ line: String, _ open: Fence) -> Bool {
    guard let rest = droppingQuotes(line, depth: open.quoteDepth)?.drop(while: isIndent), let run = fenceRun(rest) else { return false }
    return run.marker == open.marker && run.length >= open.length && rest.dropFirst(run.length).allSatisfy(\.isWhitespace)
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
