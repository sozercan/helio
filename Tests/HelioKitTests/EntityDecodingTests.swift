import Testing
@testable import HelioKit

struct EntityDecodingTests {
  @Test func decodesNamedEntities() {
    #expect("Tom &amp; Jerry".escape == "Tom & Jerry")
    #expect("&lt;b&gt;&quot;hi&quot;&apos;".escape == "<b>\"hi\"'")
    #expect("&copy; 2026 &mdash; &hearts;".escape == "© 2026 — ♥")
    #expect("a&nbsp;b".escape == "a\u{00A0}b")
  }

  @Test func decodesNumericEntities() {
    #expect("&#39;quoted&#39;".escape == "'quoted'")
    #expect("&#x2F;r&#X2f;swift".escape == "/r/swift")
    #expect("&#128512;".escape == "😀")
    #expect("&#x1F600;".escape == "😀")
    #expect(("&#" + String(repeating: "0", count: 40) + "65;").escape == "A")
  }

  @Test func decodesOnlyOneLevel() {
    #expect("&amp;amp;".escape == "&amp;")
    #expect("&amp;lt;".escape == "&lt;")
  }

  @Test func decodesPreviewImageURLs() {
    let url = "https://preview.redd.it/abc.jpg?width=640&amp;crop=smart&amp;auto=webp&amp;s=placeholder"
    #expect(url.escape == "https://preview.redd.it/abc.jpg?width=640&crop=smart&auto=webp&s=placeholder")
  }

  @Test func leavesTextWithoutEntitiesAlone() {
    #expect("".escape.isEmpty)
    #expect("plain title".escape == "plain title")
    #expect("https://example.com/?a=1&b=2".escape == "https://example.com/?a=1&b=2")
    #expect("trailing &".escape == "trailing &")
  }

  @Test func keepsUnknownAndInvalidEntities() {
    #expect("&bogus; &;".escape == "&bogus; &;")
    #expect("&#; &#x; &#xZZ;".escape == "&#; &#x; &#xZZ;")
    #expect("&#xD800; &#1114112;".escape == "&#xD800; &#1114112;")
  }

  @Test func decodesEntitiesAfterABareAmpersand() {
    #expect("R&D &gt; 5;".escape == "R&D > 5;")
    #expect("Q&A &amp; more".escape == "Q&A & more")
    #expect("?a=1&b=2&amp;c=3".escape == "?a=1&b=2&c=3")
    #expect("&&amp;".escape == "&&")
    #expect("&amp no semicolon, then &lt;".escape == "&amp no semicolon, then <")
  }

  @Test(.timeLimit(.minutes(1))) func staysLinearOnAmpersandHeavyText() {
    let text = String(repeating: "&", count: 200_000) + ";"
    #expect(text.escape == text)
    let spaced = String(repeating: "& ", count: 100_000) + "&gt;"
    #expect(spaced.escape == String(repeating: "& ", count: 100_000) + ">")
    let runs = String(repeating: "&" + String(repeating: "a", count: 1000), count: 200) + ";"
    #expect(runs.escape == runs)
  }
}
