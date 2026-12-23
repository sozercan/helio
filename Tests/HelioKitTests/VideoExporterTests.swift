import AVFoundation
import Foundation
import Testing
@testable import HelioKit

private final class VideoExporterStubProtocol: URLProtocol, @unchecked Sendable {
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
struct VideoExporterTests {
  @Test func picksHighestBitrateVideoAndAudioFromDASH() throws {
    let mpd = """
    <?xml version="1.0" encoding="UTF-8"?>
    <MPD xmlns="urn:mpeg:dash:schema:mpd:2011">
      <Period>
        <AdaptationSet contentType="video">
          <Representation bandwidth="500000" width="640" height="360">
            <BaseURL>CMAF_360.mp4</BaseURL>
          </Representation>
          <Representation bandwidth="2400000" width="1280" height="720">
            <BaseURL>CMAF_720.mp4</BaseURL>
          </Representation>
        </AdaptationSet>
        <AdaptationSet contentType="audio">
          <Representation bandwidth="64000">
            <BaseURL>CMAF_AUDIO_64.mp4</BaseURL>
          </Representation>
          <Representation bandwidth="128000">
            <BaseURL>CMAF_AUDIO_128.mp4</BaseURL>
          </Representation>
        </AdaptationSet>
      </Period>
    </MPD>
    """
    let baseURL = try #require(URL(string: "https://v.redd.it/abc123/"))
    let tracks = try #require(VideoExporter.bestDASHTracks(fromDASHData: Data(mpd.utf8), baseURL: baseURL))
    #expect(tracks.videoURL.absoluteString == "https://v.redd.it/abc123/CMAF_720.mp4")
    #expect(tracks.audioURL?.absoluteString == "https://v.redd.it/abc123/CMAF_AUDIO_128.mp4")
    #expect(tracks.expectsAudio)
  }

  @Test func rejectsOffHostDASHExportURLs() throws {
    let mpd = """
    <?xml version="1.0" encoding="UTF-8"?>
    <MPD xmlns="urn:mpeg:dash:schema:mpd:2011">
      <Period>
        <AdaptationSet contentType="video">
          <Representation bandwidth="1000000" width="1280" height="720">
            <BaseURL>https://evil.example.com/video.mp4</BaseURL>
          </Representation>
        </AdaptationSet>
      </Period>
    </MPD>
    """
    let baseURL = try #require(URL(string: "https://v.redd.it/abc123/"))
    #expect(VideoExporter.bestDASHTracks(fromDASHData: Data(mpd.utf8), baseURL: baseURL) == nil)
  }

  @Test func refusesSilentFallbackWhenAdvertisedDASHAudioFails() async throws {
    let mpd = """
    <?xml version="1.0" encoding="UTF-8"?>
    <MPD xmlns="urn:mpeg:dash:schema:mpd:2011">
      <Period>
        <AdaptationSet contentType="video">
          <Representation bandwidth="1000000" width="1280" height="720">
            <BaseURL>CMAF_720.mp4</BaseURL>
          </Representation>
        </AdaptationSet>
        <AdaptationSet contentType="audio">
          <Representation bandwidth="128000">
            <BaseURL>CMAF_AUDIO_128.mp4</BaseURL>
          </Representation>
        </AdaptationSet>
      </Period>
    </MPD>
    """
    var requestedPaths: [String] = []
    let lock = NSLock()
    VideoExporterStubProtocol.handler = { request in
      let url = try #require(request.url)
      lock.withLock { requestedPaths.append(url.lastPathComponent) }
      if url.lastPathComponent == "DASHPlaylist.mpd" {
        let resp = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/dash+xml"]))
        return (resp, Data(mpd.utf8))
      }
      if url.lastPathComponent == "CMAF_720.mp4" {
        let resp = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "video/mp4"]))
        return (resp, Data([0x00, 0x00, 0x00, 0x18]))
      }
      let resp = try #require(HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil))
      return (resp, Data())
    }
    defer { VideoExporterStubProtocol.handler = nil }

    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [VideoExporterStubProtocol.self]
    let session = URLSession(configuration: config)
    defer { session.invalidateAndCancel() }

    let hls = try #require(URL(string: "https://v.redd.it/abc123/HLSPlaylist.m3u8"))
    let fallback = try #require(URL(string: "https://v.redd.it/abc123/DASH_720.mp4"))
    let exported = await VideoExporter.exportToTemporaryMP4(url: hls, dashURL: nil, fallbackURL: fallback, session: session)

    #expect(exported == nil)
    #expect(!requestedPaths.contains("DASH_720.mp4"))
  }

  @MainActor
  @Test func preservesPlaybackRateAcrossReactivationAndRestoresDefaultRateOnRelease() throws {
    let url = try #require(URL(string: "https://v.redd.it/abc123/DASH_720.mp4"))
    let holder = VideoPlayerHolder(url: url)
    let player = try #require(holder.player)
    player.defaultRate = 1.0

    let video = SharedVideo.get(url: url, size: MediaSize(width: 1280, height: 720))
    let lightbox = LightBoxVideo(video: video, holder: holder)
    lightbox.activate()
    lightbox.playbackRate = 2.0
    #expect(player.defaultRate == 2.0)

    lightbox.deactivate()
    #expect(player.defaultRate == 1.0)

    lightbox.activate()
    #expect(player.defaultRate == 2.0)

    lightbox.release()
    #expect(player.defaultRate == 1.0)
  }
}
