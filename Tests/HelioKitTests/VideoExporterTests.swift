import Foundation
import Testing
@testable import HelioKit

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
}
