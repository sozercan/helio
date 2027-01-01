import AVFoundation
import Defaults
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import HelioKit

@MainActor @Observable
private final class Scene {
  var phase = ScenePhase.active
  var showsVideo = true
  let presenter = LightBoxPresenter()
}

private struct Row<Content: View>: View {
  let scene: Scene
  @ViewBuilder var content: Content

  var body: some View {
    Group {
      if scene.showsVideo {
        content
      }
    }
    .environment(\.scenePhase, scene.phase)
    .environment(\.lightBoxPresenter, scene.presenter)
  }
}

private func makeVideo(seconds: Int) async throws -> URL {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
  let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
  let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64,
  ])
  let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
  writer.add(input)
  #expect(writer.startWriting())
  writer.startSession(atSourceTime: .zero)
  var buffer: CVPixelBuffer?
  CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &buffer)
  let frame = try #require(buffer)
  for index in 0 ... seconds * 10 {
    while !input.isReadyForMoreMediaData, writer.status == .writing {
      try await Task.sleep(for: .milliseconds(5))
    }
    try #require(writer.status == .writing && adaptor.append(frame, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: 10)), "\(String(describing: writer.error))")
  }
  input.markAsFinished()
  await writer.finishWriting()
  try #require(writer.status == .completed, "\(String(describing: writer.error))")
  return url
}

private enum AirPlay {
  nonisolated(unsafe) static let key = malloc(1)!
  static let stub: Void = {
    let isActive: @convention(block) (AVPlayer) -> Bool = { objc_getAssociatedObject($0, key) != nil }
    method_setImplementation(class_getInstanceMethod(AVPlayer.self, #selector(getter: AVPlayer.isExternalPlaybackActive))!, imp_implementationWithBlock(isActive))
  }()

  static func set(_ active: Bool, on player: AVPlayer) {
    stub
    player.willChangeValue(for: \.isExternalPlaybackActive)
    objc_setAssociatedObject(player, key, active ? true : nil, .OBJC_ASSOCIATION_RETAIN)
    player.didChangeValue(for: \.isExternalPlaybackActive)
  }
}

@MainActor
#if targetEnvironment(macCatalyst)
  @Suite(.enabled(if: Bundle.main.bundleURL.pathExtension == "app", "Catalyst needs an application host to create a UIWindow"))
#endif
struct VideoPlayerPostTests {
  private let scene = Scene()
  private let window: UIWindow

  init() throws {
    #if targetEnvironment(macCatalyst)
      window = try UIWindow(windowScene: #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
    #else
      window = UIWindow()
    #endif
    window.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
  }

  private func show(_ content: some View) {
    window.rootViewController = UIHostingController(rootView: Row(scene: scene) { content })
    window.isHidden = false
  }

  @discardableResult
  private func showVideo(_ url: URL) throws -> VideoPlayerHolder {
    try #require(UIAccessibility.isVideoAutoplayEnabled && Defaults[.VideoDefSettings].autoPlay)
    let row = VideoPlayerPost(cachedVideo: SharedVideo(url: url, size: .square), markAsSeen: nil, contentWidth: 300, url: url, maxMediaHeightScreenPercentage: .original)
    show(row)
    return try #require(Mirror(reflecting: row).descendant("_holder", "_value") as? VideoPlayerHolder)
  }

  private func find(in view: UIView) -> AVPlayer? {
    (view as? PlayerLayerHostView)?.playerLayer.player ?? view.subviews.lazy.compactMap { find(in: $0) }.first
  }

  private func player() async throws -> AVPlayer {
    await wait { find(in: window) != nil }
    return try #require(find(in: window))
  }

  private func wait(_ condition: () -> Bool) async {
    for _ in 0 ..< 1200 where !condition() {
      try? await Task.sleep(for: .milliseconds(50))
    }
  }

  private func settle() async throws {
    try await Task.sleep(for: .milliseconds(300))
  }

  @Test func pausesInTheBackgroundAndContinuesFromTheSamePlace() async throws {
    let url = try await makeVideo(seconds: 30)
    defer { try? FileManager.default.removeItem(at: url) }
    try showVideo(url)
    let player = try await player()
    await wait { player.currentTime().seconds > 0.5 }
    #expect(player.rate == 1)
    #expect(!player.preventsDisplaySleepDuringVideoPlayback)

    scene.phase = .inactive
    try await settle()
    #expect(player.rate == 1)

    scene.phase = .background
    await wait { player.rate == 0 }
    #expect(player.rate == 0)
    let paused = player.currentTime().seconds
    #expect(paused > 0.5)

    scene.phase = .inactive
    await wait { player.rate == 1 }
    #expect(player.rate == 1)
    #expect(player.currentTime().seconds >= paused - 0.1)
    window.isHidden = true
  }

  @Test func videoShownInTheBackgroundWaitsForTheWindow() async throws {
    let url = try await makeVideo(seconds: 30)
    defer { try? FileManager.default.removeItem(at: url) }
    scene.phase = .background
    try showVideo(url)
    let player = try await player()
    await wait { player.currentItem?.status == .readyToPlay }
    #expect(player.currentItem?.status == .readyToPlay)
    try await settle()
    #expect(player.rate == 0)

    scene.phase = .active
    await wait { player.rate == 1 }
    #expect(player.rate == 1)
    window.isHidden = true
  }

  @Test func reloadInTheBackgroundDoesNotStartPlaying() async throws {
    let url = try await makeVideo(seconds: 30)
    defer { try? FileManager.default.removeItem(at: url) }
    scene.phase = .background
    try showVideo(url)
    let player = try await player()
    let first = try #require(player.currentItem)
    try await settle()
    NotificationCenter.default.post(name: .AVPlayerItemFailedToPlayToEndTime, object: first)
    await wait { player.currentItem !== first && player.currentItem?.status == .readyToPlay }
    #expect(player.currentItem !== first)
    #expect(player.currentItem?.status == .readyToPlay)
    try await settle()
    #expect(player.rate == 0)

    scene.phase = .active
    await wait { player.rate == 1 }
    #expect(player.rate == 1)
    window.isHidden = true
  }

  @Test func reloadInTheBackgroundPausesAVideoWhosePauseWasRejected() async throws {
    let url = try await makeVideo(seconds: 30)
    defer { try? FileManager.default.removeItem(at: url) }
    try showVideo(url)
    let player = try await player()
    await wait { player.rate == 1 }
    scene.phase = .background
    await wait { player.rate == 0 }
    let first = try #require(player.currentItem)
    player.play()
    try await settle()
    #expect(player.rate == 1)

    NotificationCenter.default.post(name: .AVPlayerItemFailedToPlayToEndTime, object: first)
    await wait { player.currentItem !== first && player.rate == 0 }
    #expect(player.currentItem !== first)
    #expect(player.rate == 0)

    scene.phase = .active
    await wait { player.rate == 1 }
    #expect(player.rate == 1)
    window.isHidden = true
  }

  private func cover() {
    scene.presenter.timeline = LightBoxTimeline(pages: [], start: 0)
  }

  @Test func pausesBehindTheFullscreenViewerAndContinuesFromTheSamePlace() async throws {
    let url = try await makeVideo(seconds: 30)
    defer { try? FileManager.default.removeItem(at: url) }
    try showVideo(url)
    let player = try await player()
    await wait { player.currentTime().seconds > 0.5 }
    #expect(player.rate == 1)

    cover()
    await wait { player.rate == 0 }
    #expect(player.rate == 0)
    let paused = player.currentTime().seconds

    scene.phase = .background
    try await settle()
    scene.phase = .active
    try await settle()
    #expect(player.rate == 0)
    #expect(find(in: window) === player)
    #expect(abs(player.currentTime().seconds - paused) < 0.5)

    scene.presenter.timeline = nil
    await wait { player.rate == 1 }
    #expect(player.rate == 1)
    #expect(player.currentTime().seconds > paused - 0.5)
    window.isHidden = true
  }

  @Test func closingTheViewerInTheBackgroundWaitsForTheWindow() async throws {
    let url = try await makeVideo(seconds: 30)
    defer { try? FileManager.default.removeItem(at: url) }
    try showVideo(url)
    let player = try await player()
    await wait { player.rate == 1 }
    cover()
    await wait { player.rate == 0 }
    scene.phase = .background
    try await settle()
    scene.presenter.timeline = nil
    try await settle()
    #expect(player.rate == 0)

    scene.phase = .active
    await wait { player.rate == 1 }
    #expect(player.rate == 1)
    window.isHidden = true
  }

  @Test func videoShownBehindTheViewerPlaysBrieflyThenWaitsForItToClose() async throws {
    let url = try await makeVideo(seconds: 30)
    defer { try? FileManager.default.removeItem(at: url) }
    cover()
    try showVideo(url)
    let player = try await player()
    await wait { player.rate == 1 }
    #expect(player.rate == 1)
    await wait { player.rate == 0 }
    let first = try #require(player.currentItem)
    #expect(player.rate == 0)
    #expect(first.currentTime().seconds > 0.5)

    player.play()
    NotificationCenter.default.post(name: .AVPlayerItemFailedToPlayToEndTime, object: first)
    await wait { player.currentItem !== first && player.currentItem?.status == .readyToPlay && player.rate == 0 }
    #expect(player.currentItem !== first)
    try await settle()
    #expect(player.rate == 0)

    scene.presenter.timeline = nil
    await wait { player.rate == 1 }
    #expect(player.rate == 1)
    window.isHidden = true
  }

  @Test func onlyPlaybackCountsForAVideoShownBehindTheViewer() async throws {
    let url = try await makeVideo(seconds: 30)
    defer { try? FileManager.default.removeItem(at: url) }
    cover()
    try showVideo(url)
    let player = try await player()
    await wait { player.timeControlStatus == .playing }
    scene.phase = .background
    await wait { player.rate == 0 }
    #expect(player.rate == 0)
    try await Task.sleep(for: .seconds(VideoPlayerPost.settlingSeconds + 1))

    scene.phase = .active
    await wait { player.rate == 1 }
    #expect(player.rate == 1)
    await wait { player.rate == 0 }
    #expect(player.rate == 0)
    window.isHidden = true
  }

  @Test func videoShownBehindTheViewerWaitsWhenTheViewerOpensAgain() async throws {
    let url = try await makeVideo(seconds: 30)
    defer { try? FileManager.default.removeItem(at: url) }
    cover()
    try showVideo(url)
    let player = try await player()
    await wait { player.rate == 1 }
    scene.phase = .background
    await wait { player.rate == 0 }

    scene.presenter.timeline = nil
    scene.phase = .active
    await wait { player.rate == 1 }
    #expect(player.rate == 1)
    scene.phase = .background
    await wait { player.rate == 0 }

    cover()
    try await settle()
    scene.phase = .active
    try await settle()
    #expect(player.rate == 0)
    scene.presenter.timeline = nil
    await wait { player.rate == 1 }
    #expect(player.rate == 1)
    window.isHidden = true
  }

  @Test func closingTheViewerDoesNotRestartAVideoPausedOverAirPlay() async throws {
    let url = try await makeVideo(seconds: 30)
    defer { try? FileManager.default.removeItem(at: url) }
    try showVideo(url)
    let player = try await player()
    await wait { player.timeControlStatus == .playing }
    AirPlay.set(true, on: player)

    cover()
    try await settle()
    #expect(player.rate == 1)
    player.pause()
    scene.presenter.timeline = nil
    try await settle()
    #expect(player.rate == 0)
    window.isHidden = true
  }

  @Test func videoPausesWhenAirPlayEndsBehindTheViewer() async throws {
    let url = try await makeVideo(seconds: 30)
    defer { try? FileManager.default.removeItem(at: url) }
    let holder = try showVideo(url)
    let player = try await player()
    await wait { player.timeControlStatus == .playing }
    AirPlay.set(true, on: player)
    await wait { holder.isOnAirPlay }
    #expect(holder.isOnAirPlay)
    cover()
    try await settle()
    #expect(player.rate == 1)

    AirPlay.set(false, on: player)
    await wait { player.rate == 0 }
    #expect(player.rate == 0)
    scene.presenter.timeline = nil
    await wait { player.rate == 1 }
    #expect(player.rate == 1)
    window.isHidden = true
  }

  @Test func openedVideoPlaysOnInTheFeedAfterTheViewerCloses() async throws {
    let url = try await makeVideo(seconds: 60)
    defer { try? FileManager.default.removeItem(at: url) }
    let holder = try showVideo(url)
    let player = try await player()
    await wait { player.timeControlStatus == .playing }
    let video = SharedVideo(url: url, size: .square)
    let viewer = LightBoxVideo(video: video, holder: holder)
    scene.presenter.timeline = LightBoxTimeline(pages: [LightBoxPage(media: .video(video, holder: holder), post: LightBoxPost(key: "opened"), index: 0, count: 1)], start: 0)
    viewer.activate()
    await wait { viewer.isPlaying }
    viewer.playbackRate = 2
    try await settle()
    #expect(player.rate == 2)
    let watched = player.currentTime().seconds

    scene.presenter.timeline = nil
    await wait { player.rate == 1 }
    viewer.release()
    try await settle()
    #expect(player.rate == 1)
    #expect(player.volume == 0)
    #expect(!player.preventsDisplaySleepDuringVideoPlayback)
    #expect(player.currentTime().seconds >= watched)
    window.isHidden = true
  }

  @Test func theViewersOwnVideoAndPictureInPictureKeepPlaying() async throws {
    let url = try await makeVideo(seconds: 30)
    defer { try? FileManager.default.removeItem(at: url) }
    let holder = try showVideo(url)
    let player = try await player()
    await wait { player.rate == 1 }
    #expect(holder.player === player)
    let page = LightBoxPage(media: .video(SharedVideo(url: url, size: .square), holder: holder), post: LightBoxPost(key: "opened"), index: 0, count: 1)
    scene.presenter.timeline = LightBoxTimeline(pages: [page], start: 0)
    try await settle()
    #expect(player.rate == 1)

    let owner = NSObject()
    PictureInPicture.shared.begin(holder, owner: owner)
    cover()
    try await settle()
    #expect(player.rate == 1)

    PictureInPicture.shared.end(owner)
    await wait { player.rate == 0 }
    #expect(player.rate == 0)

    scene.presenter.timeline = nil
    await wait { player.rate == 1 }
    #expect(player.rate == 1)
    window.isHidden = true
  }

  @Test func onlyTheFullscreenViewerKeepsTheDisplayAwake() throws {
    let url = try #require(URL(string: "file:///placeholder.mp4"))
    let holder = VideoPlayerHolder(url: url)
    let viewer = LightBoxVideo(video: SharedVideo(url: url, size: .square), holder: holder)
    let player = try #require(holder.player)
    #expect(!player.preventsDisplaySleepDuringVideoPlayback)
    viewer.activate()
    #expect(player.preventsDisplaySleepDuringVideoPlayback)
    viewer.release()
    #expect(!player.preventsDisplaySleepDuringVideoPlayback)
  }

  @Test func returningDoesNotRestartAFullscreenVideoTheUserPaused() async throws {
    let url = try await makeVideo(seconds: 30)
    defer { try? FileManager.default.removeItem(at: url) }
    let viewer = LightBoxVideo(video: SharedVideo(url: url, size: .square), holder: nil)
    let player = try #require(viewer.player)
    viewer.activate()
    await wait { player.currentItem?.status == .readyToPlay }

    player.pause()
    viewer.resume()
    #expect(player.rate == 1)

    viewer.pause()
    viewer.resume()
    #expect(player.rate == 0)
    viewer.release()
  }

  @Test func anEarlierViewerDoesNotLetTheDisplaySleepUnderANewerOne() throws {
    let holder = try VideoPlayerHolder(url: #require(URL(string: "file:///placeholder.mp4")))
    let earlier = NSObject(), newer = NSObject()
    holder.beginViewing(earlier)
    holder.beginViewing(newer)
    holder.endViewing(earlier)
    #expect(holder.player?.preventsDisplaySleepDuringVideoPlayback == true)
    holder.endViewing(newer)
    #expect(holder.player?.preventsDisplaySleepDuringVideoPlayback == false)
  }

  @Test func gifVideoShownInTheBackgroundWaitsForTheWindow() async throws {
    let url = try await makeVideo(seconds: 30)
    defer { try? FileManager.default.removeItem(at: url) }
    scene.phase = .background
    show(LoopingVideo(url: url) {}.frame(width: 300, height: 300))
    let player = try await player()
    await wait { player.currentItem?.status == .readyToPlay }
    #expect(player.currentItem?.status == .readyToPlay)
    try await settle()
    #expect(player.rate == 0)

    scene.phase = .inactive
    await wait { player.rate == 1 }
    #expect(player.rate == 1)
    window.isHidden = true
  }

  @Test func gifVideoPausesBehindTheFullscreenViewer() async throws {
    let url = try await makeVideo(seconds: 30)
    defer { try? FileManager.default.removeItem(at: url) }
    cover()
    show(LoopingVideo(url: url) {}.frame(width: 300, height: 300))
    let player = try await player()
    await wait { player.currentItem?.status == .readyToPlay }
    try await settle()
    #expect(player.rate == 0)

    scene.presenter.timeline = nil
    await wait { player.rate == 1 }
    #expect(player.rate == 1)

    cover()
    await wait { player.rate == 0 }
    #expect(player.rate == 0)
    scene.phase = .background
    try await settle()
    scene.phase = .active
    try await settle()
    #expect(player.rate == 0)
    window.isHidden = true
  }
}
