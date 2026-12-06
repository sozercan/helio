import Foundation
import Testing
@testable import HelioKit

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
}
