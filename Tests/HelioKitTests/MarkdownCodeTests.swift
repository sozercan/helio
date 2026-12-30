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
    #expect(MarkdownUtil.formatForMarkdown(text) == "`https://example.com/page` and [https://example.com/other](https://example.com/other)")
    let fenced = "```swift\nlet url = \"https://i.imgur.com/a.gif\"\n```"
    #expect(MarkdownUtil.formatForMarkdown(fenced) == fenced)
  }

  @Test func leavesMentionsInsideCodeAlone() {
    let text = "ask u/someone in r/swift: `u/someone r/swift`"
    #expect(MarkdownUtil.formatForMarkdown(text) == "ask [u/someone](helioapp://u/someone) in [r/swift](helioapp://r/swift): `u/someone r/swift`")
    #expect(MarkdownUtil.formatForMarkdown("thanks u/some-one_else, r/swift") == "thanks [u/some-one_else](helioapp://u/some-one_else), [r/swift](helioapp://r/swift)")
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

  @Test func keepsProtectingCodeWhenTheTextHasPrivateUseCharacters() {
    let text = "\u{F0000} `>!value!<` >!hidden!<"
    #expect(MarkdownUtil.formatForMarkdown(text, showSpoiler: false) == "\u{F0000} `>!value!<` ■")
  }

  @Test func treatsDeeplyIndentedFencesAsCode() {
    #expect(MarkdownUtil.formatForMarkdown("    ~~~\n\n>!secret!<", showSpoiler: false) == "    ~~~\n\n■")
    let text = "```\n    ```\n>!value!<\n```\n>!secret!<"
    #expect(MarkdownUtil.formatForMarkdown(text, showSpoiler: false) == "```\n    ```\n>!value!<\n```\n■")
  }

  @Test func endsUnclosedFencesAtTheEndOfTheirListItem() {
    let text = "- item\n  ~~~\n  code\n\n>!secret!<"
    #expect(MarkdownUtil.formatForMarkdown(text, showSpoiler: false) == "- item\n  ~~~\n  code\n\n■")
    let nested = "- a\n  - b\n    ```\n    >!value!<\n    ```"
    #expect(MarkdownUtil.formatForMarkdown(nested, showSpoiler: false) == nested)
    let quoted = "> ```\n>r/swift\n> ```"
    #expect(MarkdownUtil.formatForMarkdown(quoted) == quoted)
  }

  @Test func keepsBareURLsOffAdjacentCodeSpans() {
    #expect(MarkdownUtil.formatForMarkdown("https://example.com` a `tail") == "[https://example.com](https://example.com)` a `tail")
    let image = MarkdownUtil.formatForMarkdown("https://i.imgur.com/a.gif?x=`b`")
    #expect(image.hasSuffix("`b`"))
    #expect(image.components(separatedBy: "`b`").count == 2)
  }

  @Test func treatsDeeplyIndentedQuoteMarkersAsCode() {
    #expect(MarkdownUtil.formatForMarkdown("    > ~~~\n    > code\n>!secret!<", showSpoiler: false) == "    > ~~~\n    > code\n■")
  }
}

struct MarkdownLinkTextTests {
  @Test func decodesEntitiesWithoutLinksOrSpoilers() {
    #expect(MarkdownUtil.formatForMarkdown("🌱 &lt; &gt; &Hat; a&amp;nbsp;b") == "🌱 < > ^ a b")
  }

  @Test func leavesURLsAndMentionsInsideLinkTextAlone() {
    #expect(MarkdownUtil.formatForMarkdown("[see https://example.com/page](https://example.com/page)") == "[see https://example.com/page](https://example.com/page)")
    #expect(MarkdownUtil.formatForMarkdown("[ask u/someone in r/swift](https://example.com)") == "[ask u/someone in r/swift](https://example.com)")
    #expect(MarkdownUtil.formatForMarkdown("[look https://example.com/a.png](https://example.com/a.png)") == "[look https://example.com/a.png](https://example.com/a.png)")
    let relative = "[see u/someone](/r/swift/wiki)"
    #expect(MarkdownUtil.formatForMarkdown(relative) == relative)
  }

  @Test func stillLinksBareURLsAndMentionsBesideLinks() {
    let text = "[docs](https://example.com/docs) then https://example.com/other and u/someone"
    #expect(MarkdownUtil.formatForMarkdown(text) == "[docs](https://example.com/docs) then [https://example.com/other](https://example.com/other) and [u/someone](helioapp://u/someone)")
  }

  @Test func stopsABareURLAtATableCellBorder() {
    #expect(MarkdownUtil.formatForMarkdown("| https://example.com | b |") == "| [https://example.com](https://example.com) | b |")
  }

  @Test func hidesSpoilersThatWrapOntoAnotherLine() {
    #expect(MarkdownUtil.formatForMarkdown(">!first\nsecond!< after", showSpoiler: false) == "■ after")
    #expect(MarkdownUtil.formatForMarkdown(">!first\nsecond!< after", showSpoiler: true) == "first\nsecond after")
  }

  @Test func neverPairsSpoilerMarkersAcrossParagraphs() {
    let text = ">!opened\n\nlater !< closed"
    #expect(MarkdownUtil.formatForMarkdown(text, showSpoiler: false) == text)
    #expect(MarkdownUtil.formatForMarkdown(text, showSpoiler: true) == text)
  }

  @Test func revealingSpoilersKeepsUnpairedMarkers() {
    #expect(MarkdownUtil.formatForMarkdown(">!secret!< love you !<3", showSpoiler: true) == "secret love you !<3")
  }
}

struct MarkdownPlainTextTests {
  @Test func passesUnicodeAndStandardMarkdownThroughToTheParser() {
    let text = "Cafe\u{301} ☕️ _東京_ and `code`"
    #expect(MarkdownUtil.formatForMarkdown(text).utf8.elementsEqual(text.utf8))
    #expect(RedditMarkdown(text).plainText == "Cafe\u{301} ☕️ 東京 and code")
  }

  @Test func copiesTheWordsTheReaderSees() {
    let text = "**Bold** and *italic* with [a link](https://example.com) and >!a secret!<\n\n> quoted"
    #expect(RedditMarkdown(text).plainText == "Bold and italic with a link and a secret\n\nquoted")
  }
}
