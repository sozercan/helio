import Foundation
import Synchronization
import Testing
@testable import HelioKit

private final class PreviewStreamProtocol: URLProtocol, @unchecked Sendable {
  static let stopped = Mutex<AsyncStream<Void>.Continuation?>(nil)

  override static func canInit(with _: URLRequest) -> Bool {
    true
  }

  override static func canonicalRequest(for request: URLRequest) -> URLRequest {
    request
  }

  override func startLoading() {
    let url = request.url!
    let response = HTTPURLResponse(url: url, statusCode: 206, httpVersion: nil, headerFields: ["Content-Type": "text/html; charset=utf-8"])!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    var prefix = """
    <meta property="og:title" content="News">
    <meta property="og:description" content="Article">
    <meta property="og:image" content="/photo.jpg">
    """
    if url.path == "/complete" {
      prefix += #"<meta property="og:url" content="/early">"#
    }
    client?.urlProtocol(self, didLoad: Data(prefix.padding(toLength: 4096, withPad: " ", startingAt: 0).utf8))
    if url.path == "/partial" {
      client?.urlProtocol(self, didLoad: Data(#"<meta property="og:url" content="/late">"#.utf8))
      client?.urlProtocolDidFinishLoading(self)
    }
  }

  override func stopLoading() {
    if request.url?.path == "/complete" {
      Self.stopped.withLock { $0 }?.yield(())
    }
  }
}

struct WebHTMLMetadataTests {
  private func streamingSession() -> URLSession {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [PreviewStreamProtocol.self]
    return URLSession(configuration: configuration)
  }

  @Test func completePrefixCancelsAnUnfinishedTransfer() async throws {
    let url = try #require(URL(string: "https://example.test/complete"))
    let session = streamingSession()
    let (stops, continuation) = AsyncStream<Void>.makeStream()
    PreviewStreamProtocol.stopped.withLock { $0 = continuation }
    let deadline = Task {
      try await Task.sleep(for: .seconds(60))
      continuation.finish()
      session.invalidateAndCancel()
    }
    defer {
      deadline.cancel()
      PreviewStreamProtocol.stopped.withLock { $0 = nil }
      session.invalidateAndCancel()
    }
    let meta = await WebHTMLMetadata.fetchBounded(url: url, session: session, timeout: 120)
    #expect(meta?.url == "https://example.test/early")
    var iterator = stops.makeAsyncIterator()
    let stopped: Void? = await iterator.next()
    #expect(stopped != nil)
  }

  @Test func incompletePrefixReadsTheLaterCanonicalURL() async throws {
    let url = try #require(URL(string: "https://example.test/partial"))
    let session = streamingSession()
    defer { session.invalidateAndCancel() }
    let meta = await WebHTMLMetadata.fetchBounded(url: url, session: session)
    #expect(meta?.url == "https://example.test/late")
  }

  private let card = """
  <meta property="og:title" content=" ">
  <meta property="OG:TITLE" content="Café &amp; News">
  <meta property="og:title" content="Later title">
  <meta name="og:description" content="A > B">
  <meta property="og:image" content="/image.jpg">
  <meta property="og:url" content="story">
  """

  @Test func completePrefixUsesFirstNonemptyValuesAndResponseURL() throws {
    let base = try #require(URL(string: "https://example.com/news/page"))
    let html = "<!-- <meta property='og:title' content='Draft'> --><title>Fallback</title>" + card + "<script>"
    var data = Data(html.utf8)
    data.append(contentsOf: [0xE2, 0x82])
    let meta = try #require(WebHTMLMetadata.completeOpenGraph(in: data, contentType: "text/html; charset=UTF-8", baseURL: base))
    #expect(meta.title == "Café & News")
    #expect(meta.description == "A > B")
    #expect(meta.image == "https://example.com/image.jpg")
    #expect(meta.url == "https://example.com/news/story")
  }

  @Test func prefixRequiresFixedUTF8Encoding() throws {
    let base = try #require(URL(string: "https://example.com/"))
    let data = Data(card.utf8)
    for type in [nil, "text/html", "text/html; charset=unknown", "text/html; charset=windows-1252"] {
      #expect(WebHTMLMetadata.completeOpenGraph(in: data, contentType: type, baseURL: base) == nil)
    }
    let bom = Data([0xEF, 0xBB, 0xBF]) + data
    #expect(WebHTMLMetadata.completeOpenGraph(in: bom, contentType: "text/html; charset=windows-1252", baseURL: base)?.title == "Café & News")
    let utf16 = Data([0xFF, 0xFE]) + data
    #expect(WebHTMLMetadata.completeOpenGraph(in: utf16, contentType: "text/html; charset=utf-8", baseURL: base) == nil)
  }

  @Test func prefixWaitsForRealCompleteOpenGraphTags() throws {
    let base = try #require(URL(string: "https://example.com/"))
    let urlTag = #"<meta property="og:url" content="story">"#
    let partial = String(card.dropLast(urlTag.count))
    let cases = [
      partial,
      partial + "<!-- " + urlTag + " -->",
      partial + "<script>" + urlTag,
      partial + "<style>" + urlTag + "</style>",
      partial + "<noscript>" + urlTag + "</noscript>",
      partial + "<title>" + urlTag + "</title>",
      partial + "<textarea>" + urlTag,
      partial + "<template>" + urlTag + "</template>",
      partial + "<link data-example='" + urlTag + "'>",
      partial + "<link data-example='" + urlTag,
      partial + #"<meta property="og:url" content=" ">"#,
      String(card.dropLast()),
      card.replacingOccurrences(of: "og:image", with: "og:image:secure_url"),
      card.replacingOccurrences(of: "og:description", with: "twitter:description"),
      card.replacingOccurrences(of: "Café &amp; News", with: "Access denied"),
    ]
    for html in cases {
      #expect(WebHTMLMetadata.completeOpenGraph(in: Data(html.utf8), contentType: "text/html; charset=utf-8", baseURL: base) == nil)
    }
  }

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
