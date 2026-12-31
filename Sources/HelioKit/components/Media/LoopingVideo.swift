import AVFoundation
import SwiftUI

@Observable
final class LoopingVideoPlayback {
  @ObservationIgnored let player: AVPlayer
  private(set) var failed = false
  @ObservationIgnored private var statusObservation: NSKeyValueObservation?
  @ObservationIgnored private let observers = VideoObserverBag()

  init(url: URL) {
    let item = AVPlayerItem(asset: AVURLAsset(url: url, options: [AVURLAssetOverrideMIMETypeKey: "video/mp4"]))
    player = AVPlayer(playerItem: item)
    player.isMuted = true
    player.actionAtItemEnd = .none
    player.preventsDisplaySleepDuringVideoPlayback = false
    statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
      guard item.status == .failed else { return }
      Task { @MainActor [weak self] in self?.failed = true }
    }
    let center = NotificationCenter.default
    observers.set([
      center.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak player] _ in
        player?.seek(to: .zero)
      },
      center.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] _ in
        self?.failed = true
      },
    ])
  }

  deinit {
    statusObservation?.invalidate()
    player.pause()
    player.replaceCurrentItem(with: nil)
  }
}

struct LoopingVideo: View {
  let url: URL
  var posterURL: URL?
  var onFailure: () -> Void
  @State private var playback: LoopingVideoPlayback?
  @State private var isVisible = false
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.lightBoxPresenter) private var presenter

  private var isCovered: Bool {
    presenter?.timeline != nil
  }

  var body: some View {
    Color.clear
      .overlay {
        if let posterURL {
          LazyImageOpt(url: posterURL) { state in
            state.image?
              .resizable()
              .scaledToFill()
          }
        }
      }
      .overlay {
        if let playback, isVisible {
          InlinePlayerLayer(player: playback.player)
        }
      }
      .clipped()
      .onAppear {
        isVisible = true
        let playback = playback ?? LoopingVideoPlayback(url: url)
        self.playback = playback
        if scenePhase != .background, !isCovered {
          playback.player.play()
        }
      }
      .onDisappear {
        isVisible = false
        playback?.player.pause()
      }
      .onChange(of: scenePhase) { oldPhase, phase in
        if phase == .background {
          playback?.player.pause()
        } else if phase == .active || oldPhase == .background, isVisible, !isCovered {
          playback?.player.play()
        }
      }
      .onChange(of: isCovered) { _, covered in
        if covered {
          playback?.player.pause()
        } else if isVisible, scenePhase != .background {
          playback?.player.play()
        }
      }
      .onChange(of: playback?.failed) { _, failed in
        if failed == true {
          onFailure()
        }
      }
  }
}
