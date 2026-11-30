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

  private mutating func maskBlocks(_ text: String) -> String {
    var output: [String] = []
    var prose: [String] = []
    var block: [String] = []
    var fence: Fence?

    for line in text.components(separatedBy: "\n") {
      if let open = fence {
        block.append(line)
        if Self.closes(line, open) {
          output.append(token(for: block.joined(separator: "\n")))
          block = []
          fence = nil
        }
      } else if let open = Self.opening(line) {
        if !prose.isEmpty {
          output.append(maskSpans(prose.joined(separator: "\n")))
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
      output.append(maskSpans(prose.joined(separator: "\n")))
    }
    return output.joined(separator: "\n")
  }

  private struct Fence {
    let marker: Character
    let length: Int
  }

  private static func fenceRun(_ line: String) -> (fence: Fence, rest: Substring)? {
    let trimmed = line.drop { $0 == " " || $0 == "\t" || $0 == ">" }
    guard let marker = trimmed.first, marker == "`" || marker == "~" else { return nil }
    let run = trimmed.prefix { $0 == marker }
    guard run.count >= 3 else { return nil }
    return (Fence(marker: marker, length: run.count), trimmed.dropFirst(run.count))
  }

  private static func opening(_ line: String) -> Fence? {
    guard let run = fenceRun(line) else { return nil }
    if run.fence.marker == "`", run.rest.contains("`") {
      return nil
    }
    return run.fence
  }

  private static func closes(_ line: String, _ open: Fence) -> Bool {
    guard let run = fenceRun(line) else { return false }
    return run.fence.marker == open.marker && run.fence.length >= open.length && run.rest.allSatisfy(\.isWhitespace)
  }

  private mutating func maskSpans(_ prose: String) -> String {
    guard prose.contains("`") else { return prose }
    let chars = Array(prose)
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
      if let close = Self.closingRun(chars, from: runEnd, length: runEnd - index) {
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

  private static func closingRun(_ chars: [Character], from start: Int, length: Int) -> Int? {
    var index = start
    while index < chars.count {
      if chars[index] == "`" {
        let end = runEnd(chars, from: index)
        if end - index == length {
          return end
        }
        index = end
      } else if chars[index].isNewline, startsBlankLine(chars, after: index) {
        return nil
      } else {
        index += 1
      }
    }
    return nil
  }

  private static func startsBlankLine(_ chars: [Character], after newline: Int) -> Bool {
    var index = newline + 1
    while index < chars.count, chars[index] == " " || chars[index] == "\t" {
      index += 1
    }
    return index == chars.count || chars[index].isNewline
  }
}
