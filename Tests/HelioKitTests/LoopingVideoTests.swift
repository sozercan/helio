import Foundation
import Testing
@testable import HelioKit

@MainActor
struct LoopingVideoTests {
  @Test func reportsAVideoThatCannotPlaySoTheGIFCanBeShown() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).gif")
    try Data("not a video".utf8).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    let playback = LoopingVideoPlayback(url: url)
    for _ in 0 ..< 200 where !playback.failed {
      try await Task.sleep(for: .milliseconds(50))
    }
    #expect(playback.failed)
  }

  @Test func staysSilentAndLetsTheDisplaySleep() throws {
    let playback = try LoopingVideoPlayback(url: #require(URL(string: "file:///placeholder.mp4")))
    #expect(playback.player.isMuted)
    #expect(!playback.player.preventsDisplaySleepDuringVideoPlayback)
    #expect(playback.player.actionAtItemEnd == .none)
  }
}
