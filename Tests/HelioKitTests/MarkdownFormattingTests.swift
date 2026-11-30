import Testing
@testable import HelioKit

struct MarkdownFormattingTests {
  @Test func wrapsTheSelection() {
    let result = MarkdownFormat.bold.apply(to: "make this bold", selection: 10 ..< 14)
    #expect(result.text == "make this **bold**")
    #expect(result.selection == 12 ..< 16)
  }

  @Test func insertsAPlaceholderWithoutASelection() {
    let result = MarkdownFormat.spoiler.apply(to: "Ending: ", selection: 8 ..< 8)
    #expect(result.text == "Ending: >!spoiler!<")
    #expect(result.selection == 10 ..< 17)
  }

  @Test func wrapsLinksAndSuperscript() {
    #expect(MarkdownFormat.link.apply(to: "docs", selection: 0 ..< 4).text == "[docs](https://)")
    #expect(MarkdownFormat.superscript.apply(to: "x2", selection: 1 ..< 2).text == "x^(2)")
  }

  @Test func prefixesEverySelectedLine() {
    let text = "intro\nfirst\nsecond\noutro"
    let result = MarkdownFormat.numberedList.apply(to: text, selection: 8 ..< 14)
    #expect(result.text == "intro\n1. first\n2. second\noutro")
    #expect(result.selection == 24 ..< 24)
    #expect(MarkdownFormat.quote.apply(to: "hello", selection: 2 ..< 2).text == "> hello")
  }

  @Test func clampsOutOfRangeSelections() {
    let result = MarkdownFormat.italic.apply(to: "hi", selection: 5 ..< 9)
    #expect(result.text == "hi*italic text*")
  }

  @Test func putsCodeBlockFencesOnTheirOwnLines() {
    let result = MarkdownFormat.codeBlock.apply(to: "before value after", selection: 7 ..< 12)
    #expect(result.text == "before \n```\nvalue\n```\n after")
    #expect(result.selection == 12 ..< 17)
    #expect(MarkdownFormat.codeBlock.apply(to: "value", selection: 0 ..< 5).text == "```\nvalue\n```")
  }

  @Test func leavesTheLineAfterASelectionEndingAtANewlineAlone() {
    let result = MarkdownFormat.numberedList.apply(to: "first\nsecond", selection: 0 ..< 6)
    #expect(result.text == "1. first\nsecond")
  }

  @Test func keepsBoundaryWhitespaceOutsideEmphasis() {
    let trailing = MarkdownFormat.bold.apply(to: "a word here", selection: 2 ..< 7)
    #expect(trailing.text == "a **word** here")
    #expect(trailing.selection == 4 ..< 8)
    let leading = MarkdownFormat.italic.apply(to: "a word", selection: 1 ..< 6)
    #expect(leading.text == "a *word*")
    #expect(leading.selection == 3 ..< 7)
  }

  @Test func lengthensCodeDelimitersAroundBackticks() {
    #expect(MarkdownFormat.code.apply(to: "`a`", selection: 0 ..< 3).text == "`` `a` ``")
    #expect(MarkdownFormat.codeBlock.apply(to: "```", selection: 0 ..< 3).text == "````\n```\n````")
  }

  @Test func handlesWindowsLineEndings() {
    let text = "first\r\nsecond"
    let result = MarkdownFormat.numberedList.apply(to: text, selection: 6 ..< 12)
    #expect(result.text == "first\r\n1. second")
    #expect(MarkdownFormat.quote.apply(to: text, selection: 0 ..< 12).text == "> first\r\n> second")
  }

  @Test func wrapsEachParagraphSeparately() {
    let result = MarkdownFormat.bold.apply(to: "first\n\nsecond", selection: 0 ..< 13)
    #expect(result.text == "**first**\n\n**second**")
    #expect(result.selection == 0 ..< 21)
    #expect(MarkdownFormat.italic.apply(to: " a\nb ", selection: 0 ..< 5).text == " *a*\n*b* ")
  }
}
