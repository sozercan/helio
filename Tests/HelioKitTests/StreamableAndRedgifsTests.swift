import Alamofire
import Foundation
import Testing
@testable import HelioKit

private final class RedgifsStubProtocol: URLProtocol, @unchecked Sendable {
  nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

  override static func canInit(with _: URLRequest) -> Bool {
    true
  }

  override static func canonicalRequest(for request: URLRequest) -> URLRequest {
    request
  }

  override func startLoading() {
    guard let handler = Self.handler else {
      client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
      return
    }
    do {
      let (response, data) = try handler(request)
      client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: data)
      client?.urlProtocolDidFinishLoading(self)
    } catch {
      client?.urlProtocol(self, didFailWithError: error)
    }
  }

  override func stopLoading() {}
}

@Suite(.serialized)
struct StreamableAndRedgifsTests {
  @Test func parsesStreamableShortCodesAcrossFormats() {
    #expect(StreamableExtracted(url: "https://streamable.com/abc123?src=player-page-share").shortCode == "abc123")
    #expect(StreamableExtracted(url: "https://streamable.com/e/abc123/?autoplay=1#t=2").shortCode == "abc123")
    #expect(StreamableExtracted(url: "https://streamable.com/s/xyz789/extra").shortCode == "xyz789")
    #expect(StreamableExtracted(url: "https://streamable.com/o/def456/").shortCode == "def456")
  }

  @Test func streamableResponseNormalizesProtocolRelativeURLAndChecksStatus() throws {
    let readyJSON = #"{"status":2,"files":{"mp4":{"url":"//cdn.streamable.com/video/mp4/abc.mp4","width":1280,"height":720},"mp4-mobile":{"url":"//cdn.streamable.com/video/mp4-mobile/abc.mp4","width":640,"height":360}}}"#
    let ready = try JSONDecoder().decode(StreamableAPIResponse.self, from: Data(readyJSON.utf8))
    let playable = try #require(ready.playableVideo)
    #expect(playable.url.absoluteString == "https://cdn.streamable.com/video/mp4/abc.mp4")
    #expect(playable.size == CGSize(width: 1280, height: 720))

    let processingJSON = #"{"status":1,"files":{"mp4":{"url":"//cdn.streamable.com/video/mp4/abc.mp4","width":1280,"height":720}}}"#
    let processing = try JSONDecoder().decode(StreamableAPIResponse.self, from: Data(processingJSON.utf8))
    #expect(processing.playableVideo == nil)

    let missingStatusJSON = #"{"files":{"mp4":{"url":"//cdn.streamable.com/video/mp4/abc.mp4","width":1280,"height":720}}}"#
    let missingStatus = try JSONDecoder().decode(StreamableAPIResponse.self, from: Data(missingStatusJSON.utf8))
    #expect(missingStatus.playableVideo == nil)
  }

  @Test func parsesExtendedRedgifsURLForms() {
    #expect(StreamableExtracted.redgifsID(from: "https://www.redgifs.com/watch/cleverfox-some-title-slug") == "cleverfox")
    #expect(StreamableExtracted.redgifsID(from: "https://www.redgifs.com/gifs/detail/CleverFox") == "cleverfox")
    #expect(StreamableExtracted.redgifsID(from: "https://www.redgifs.com/en/watch/CleverFox") == "cleverfox")
    #expect(StreamableExtracted.redgifsID(from: "https://v3.redgifs.com/CleverFox") == "cleverfox")
    #expect(StreamableExtracted.redgifsID(from: "https://media.redgifs.com/Abc.mp4") == nil)
    #expect(StreamableExtracted.redgifsID(from: "https://thumbs.redgifs.com/Abc.jpg") == nil)
  }

  @Test func classifiesRedgifsFailureReasons() throws {
    #expect(RedgifsResolver.classifyFailure(statusCode: 410, response: nil) == .notFound)
    #expect(RedgifsResolver.classifyFailure(statusCode: 451, response: nil) == .unavailableInRegion)
    let imageOnly = try JSONDecoder().decode(
      RedgifsResolver.GifResponse.self,
      from: Data(#"{"gif":{"urls":{"hd":"https://thumbs.redgifs.com/a.jpg","sd":null},"width":500,"height":500,"type":2}}"#.utf8),
    )
    #expect(RedgifsResolver.classifyFailure(statusCode: 200, response: imageOnly) == .imageOnly)
    #expect(RedgifsResolver.video(from: imageOnly) == nil)
  }

  @Test func resolveSendsMatchingHeadersAndClassifiesFailures() async {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [RedgifsStubProtocol.self]
    let session = Session(configuration: config)
    let resolver = RedgifsResolver(session: session)

    var seenHeaders: [[String: String]] = []
    let lock = NSLock()
    var gifStatusCode = 404
    var gifBody = Data()

    RedgifsStubProtocol.handler = { request in
      let url = try #require(request.url)
      lock.withLock { seenHeaders.append(request.allHTTPHeaderFields ?? [:]) }
      if url.path.hasSuffix("/auth/temporary") {
        let resp = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"]))
        return (resp, Data(#"{"token":"stub-token"}"#.utf8))
      }
      let (code, body) = lock.withLock { (gifStatusCode, gifBody) }
      let resp = try #require(HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: ["Content-Type": "application/json"]))
      return (resp, body)
    }
    defer { RedgifsStubProtocol.handler = nil }

    let res404 = await resolver.resolve(id: "missing1")
    guard case .failed(.notFound) = res404 else {
      Issue.record("Expected .failed(.notFound) for 404")
      return
    }
    #expect(seenHeaders.count == 2)
    #expect(seenHeaders[0]["Referer"] == "https://www.redgifs.com/")
    #expect(seenHeaders[1]["Referer"] == "https://www.redgifs.com/")
    #expect(seenHeaders[0]["User-Agent"] == seenHeaders[1]["User-Agent"])
    #expect(seenHeaders[1]["Authorization"] == "Bearer stub-token")

    lock.withLock { gifStatusCode = 451 }
    let res451 = await resolver.resolve(id: "geo1")
    guard case .failed(.unavailableInRegion) = res451 else {
      Issue.record("Expected .failed(.unavailableInRegion) for 451")
      return
    }

    lock.withLock {
      gifStatusCode = 200
      gifBody = Data(#"{"gif":{"urls":{"hd":"https://thumbs.redgifs.com/a.jpg","sd":null},"width":500,"height":500,"type":2}}"#.utf8)
    }
    let resImg = await resolver.resolve(id: "img1")
    guard case .failed(.imageOnly) = resImg else {
      Issue.record("Expected .failed(.imageOnly) for type 2")
      return
    }
  }
}
