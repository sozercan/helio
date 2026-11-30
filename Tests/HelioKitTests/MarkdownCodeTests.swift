import Testing
@testable import HelioKit

struct MarkdownCodeTests {
  @Test func keepsSpoilersInsideCodeLiteral() {
    for showSpoiler in [true, false] {
      #expect(MarkdownUtil.formatForMarkdown("use `>!value!<` here", showSpoiler: showSpoiler) == "use `>!value!<` here")
      #expect(MarkdownUtil.formatForMarkdown("```\n>!value!<\n```", showSpoiler: showSpoiler) == "```\n>!value!<\n```")
    }
  }

  @Test func revealsAndHidesSpoilersOutsideCode() {
    let text = ">!secret!< and `>!kept!<`"
    #expect(MarkdownUtil.formatForMarkdown(text, showSpoiler: true) == "secret and `>!kept!<`")
    #expect(MarkdownUtil.formatForMarkdown(text, showSpoiler: false) == "■ and `>!kept!<`")
    #expect(MarkdownUtil.formatForMarkdown(">!a `b` c!<", showSpoiler: false) == "■")
  }

  @Test func leavesURLsInsideCodeAlone() {
    let text = "`https://example.com/page` and https://example.com/other"
    #expect(MarkdownUtil.formatForMarkdown(text) == "`https://example.com/page` and [https://example.com/other](helioapp://example.com/other)")
    let fenced = "```swift\nlet url = \"https://i.imgur.com/a.gif\"\n```"
    #expect(MarkdownUtil.formatForMarkdown(fenced) == fenced)
  }

  @Test func leavesMentionsInsideCodeAlone() {
    let text = "ask u/someone in r/swift: `u/someone r/swift`"
    #expect(MarkdownUtil.formatForMarkdown(text) == "ask [u/someone](helioapp://u/someone) in [r/swift](helioapp://r/swift): `u/someone r/swift`")
    let fenced = "~~~\nr/swift and /u/someone\n~~~"
    #expect(MarkdownUtil.formatForMarkdown(fenced) == fenced)
  }

  @Test func matchesBacktickRunsByLength() {
    #expect(MarkdownUtil.formatForMarkdown("``a ` r/swift``") == "``a ` r/swift``")
    #expect(MarkdownUtil.formatForMarkdown("a ` r/swift") == "a ` [r/swift](helioapp://r/swift)")
    #expect(MarkdownUtil.formatForMarkdown(#"\` r/swift \`"#) == #"\` [r/swift](helioapp://r/swift) \`"#)
  }

  @Test func doesNotCarryCodeSpansAcrossParagraphs() {
    #expect(MarkdownUtil.formatForMarkdown("a ` b\n\nr/swift ` c") == "a ` b\n\n[r/swift](helioapp://r/swift) ` c")
  }

  @Test func keepsFencesInQuotesAndUnclosedFences() {
    let quoted = "> ```\n> r/swift >!x!<\n> ```\nr/swift"
    #expect(MarkdownUtil.formatForMarkdown(quoted, showSpoiler: true) == "> ```\n> r/swift >!x!<\n> ```\n[r/swift](helioapp://r/swift)")
    let unclosed = "intro\n````\nr/swift\n```\nu/someone"
    #expect(MarkdownUtil.formatForMarkdown(unclosed) == unclosed)
  }

  @Test func keepsTheLineBreakBeforeAFenceAfterAMention() {
    let text = "thanks u/someone\n```\ncode\n```"
    #expect(MarkdownUtil.formatForMarkdown(text) == "thanks [u/someone](helioapp://u/someone)\n```\ncode\n```")
    #expect(MarkdownUtil.formatForMarkdown("r/a r/b") == "[r/a](helioapp://r/a) [r/b](helioapp://r/b)")
  }

  @Test func endsUnclosedQuotedFencesAtTheEndOfTheQuote() {
    let text = "> ~~~\n> code\n\n>!secret!<"
    #expect(MarkdownUtil.formatForMarkdown(text, showSpoiler: false) == "> ~~~\n> code\n\n■")
    #expect(MarkdownUtil.formatForMarkdown("> ```\n> r/swift\nr/swift") == "> ```\n> r/swift\n[r/swift](helioapp://r/swift)")
  }

  @Test func keepsFencesInListItems() {
    let text = "- ~~~\n  >!value!< r/swift\n  ~~~\n- r/swift"
    #expect(MarkdownUtil.formatForMarkdown(text, showSpoiler: true) == "- ~~~\n  >!value!< r/swift\n  ~~~\n- [r/swift](helioapp://r/swift)")
    let unclosed = "1. ```\n   r/swift\nr/swift"
    #expect(MarkdownUtil.formatForMarkdown(unclosed) == "1. ```\n   r/swift\n[r/swift](helioapp://r/swift)")
  }

  @Test func doesNotCarryCodeSpansAcrossBlockStarts() {
    #expect(MarkdownUtil.formatForMarkdown("`a\n# r/swift\nb`") == "`a\n# [r/swift](helioapp://r/swift)\nb`")
    #expect(MarkdownUtil.formatForMarkdown("`a\n- r/swift `") == "`a\n- [r/swift](helioapp://r/swift) `")
    #expect(MarkdownUtil.formatForMarkdown("`a\n---\nr/swift `") == "`a\n---\n[r/swift](helioapp://r/swift) `")
    #expect(MarkdownUtil.formatForMarkdown("`a\nr/swift`") == "`a\nr/swift`")
  }

  @Test func handlesManyUnmatchedBacktickRuns() {
    let text = (1 ... 280).map { String(repeating: "`", count: $0) + " r/swift" }.joined(separator: " ")
    let formatted = MarkdownUtil.formatForMarkdown(text)
    #expect(!formatted.contains(" r/swift"))
    #expect(formatted.components(separatedBy: "[r/swift](helioapp://r/swift)").count == 281)
  }
}
