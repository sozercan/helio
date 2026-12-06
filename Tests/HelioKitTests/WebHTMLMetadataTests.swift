import Foundation
import Testing
@testable import HelioKit

struct WebHTMLMetadataTests {
  @Test func decodesShiftJISFromMetaCharset() throws {
    let shiftJIS = try #require(WebHTMLMetadata.whatwgEncoding(for: "shift_jis"))
    let html = #"<html><head><meta charset="shift_jis"><title>テスト記事</title></head><body></body></html>"#
    let data = try #require(html.data(using: shiftJIS))
    let decoded = try #require(WebHTMLMetadata.decodeHTML(data, contentType: "text/html"))
    let baseURL = try #require(URL(string: "https://example.jp/article"))
    let meta = try #require(WebHTMLMetadata.extract(from: decoded, baseURL: baseURL))
    #expect(meta.title == "テスト記事")
  }

  @Test func toleratesTruncatedMultibyteUTF8AndQuotedGreaterThanAndSinglePassEntities() throws {
    var truncated = Data("<html><head><meta property=\"og:title\" content=\"Café A > B &amp;lt;\"></head><body>".utf8)
    truncated.append(contentsOf: [0xE2, 0x82])
    let decoded = try #require(WebHTMLMetadata.decodeHTML(truncated, contentType: "text/html; charset=utf-8"))
    let baseURL = try #require(URL(string: "https://example.com/post"))
    let meta = try #require(WebHTMLMetadata.extract(from: decoded, baseURL: baseURL))
    #expect(meta.title == "Café A > B &lt;")
  }

  @Test func fallsBackToTwitterCardsAndTitleTagAndDecodesEntities() throws {
    let html = """
    <html>
      <head>
        <title>Swift &amp; Helio &#x2014; News</title>
        <meta name="twitter:description" content="Fast &quot;privacy-first&quot; client">
        <meta name="twitter:image" content="/hero.png">
      </head>
    </html>
    """
    let baseURL = try #require(URL(string: "https://example.com/post"))
    let meta = try #require(WebHTMLMetadata.extract(from: html, baseURL: baseURL))
    #expect(meta.title == "Swift & Helio — News")
    #expect(meta.description == #"Fast "privacy-first" client"#)
    #expect(meta.image == "https://example.com/hero.png")
  }

  @Test func rejectsAntiBotChallengePages() throws {
    let cloudflare = #"<html><head><meta property="og:title" content="Just a moment..."></head></html>"#
    let baseURL = try #require(URL(string: "https://example.com/"))
    #expect(WebHTMLMetadata.extract(from: cloudflare, baseURL: baseURL) == nil)

    let normalArticle = #"<html><head><!-- <meta property="og:title" content="Draft"> --><meta property="og:title" content="How to fix Access Denied errors &amp; Caf&eacute;"></head></html>"#
    let meta = try #require(WebHTMLMetadata.extract(from: normalArticle, baseURL: baseURL))
    #expect(meta.title == "How to fix Access Denied errors & Café")

    let unterminatedScript = #"<html><head><title>Real article</title></head><body><script>var s = '<meta property="og:title" content="Draft">';"#
    let cappedMeta = try #require(WebHTMLMetadata.extract(from: unterminatedScript, baseURL: baseURL))
    #expect(cappedMeta.title == "Real article")

    let literalScriptInTitleAndAttrMeta = #"<html><head><title>Using <script> safely</title><link data-template="<meta property='og:title' content='Draft'>"><meta property="og:title" content="Actual Title"></head></html>"#
    let safeMeta = try #require(WebHTMLMetadata.extract(from: literalScriptInTitleAndAttrMeta, baseURL: baseURL))
    #expect(safeMeta.title == "Actual Title")
  }

  @Test func galleryGIFItemPopulatesPosterURLFromPreview() throws {
    var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    json["url"] = "https://www.reddit.com/gallery/g1"
    json["is_self"] = false
    json["is_gallery"] = true
    json["gallery_data"] = ["items": [["media_id": "abc123", "id": 1]]]
    json["media_metadata"] = [
      "abc123": [
        "status": "valid",
        "e": "AnimatedImage",
        "m": "image/gif",
        "s": ["x": 400, "y": 300, "gif": "https://i.redd.it/abc123.gif", "mp4": "https://preview.redd.it/abc123.gif?format=mp4"],
        "p": [["x": 200, "y": 150, "u": "https://preview.redd.it/abc123-still.png?width=200"]],
      ],
    ]
    let post = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
    let extracted = mediaExtractor(compact: false, contentWidth: 360, post)
    guard case let .imgs(imgs) = extracted else {
      Issue.record("Expected .imgs, got \(String(describing: extracted))")
      return
    }
    #expect(imgs.first?.posterURL?.absoluteString == "https://preview.redd.it/abc123-still.png?width=200")
  }
}
