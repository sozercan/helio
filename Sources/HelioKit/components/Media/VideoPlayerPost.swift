import AVFoundation
import Combine
import CoreMedia
import Defaults
import SwiftUI

@Observable
final class VideoPlayerHolder {
  @ObservationIgnored private var _player: AVPlayer?
  var player: AVPlayer? {
    if let _player {
      return _player
    }
    guard let url else { return nil }
    let created = AVPlayer(playerItem: AVPlayerItem(url: url))
    created.volume = 0.0
    created.preventsDisplaySleepDuringVideoPlayback = false
    _player = created
    externalPlaybackObservation = created.observe(\.isExternalPlaybackActive) { [weak self] _, _ in
      Task { @MainActor in
        self?.applyBufferLimit()
        self?.isOnAirPlay = self?.player?.isExternalPlaybackActive == true
      }
    }
    observeCurrentItem()
    return created
  }

  private(set) var isReadyToPlay = false
  private(set) var itemFailed = false
  private(set) var isOnAirPlay = false
  @ObservationIgnored private let url: URL?
  @ObservationIgnored private let dashURL: URL?
  @ObservationIgnored private let fallbackURL: URL?
  @ObservationIgnored private let recoverPlaylist: @Sendable (URL, URL?, URL?) async -> RedditVideoPlaylistRecovery.RecoveredSource?
  @ObservationIgnored private var recoveredSource: RedditVideoPlaylistRecovery.RecoveredSource?
  @ObservationIgnored private var resourceLoaderDelegate: AVAssetResourceLoaderDelegate?
  @ObservationIgnored private var attemptedRecovery = false
  @ObservationIgnored private var recoveryTask: Task<Void, Never>?
  @ObservationIgnored private var pendingReloadCallbacks: [@MainActor () -> Void] = []
  @ObservationIgnored private var statusObservation: NSKeyValueObservation?
  @ObservationIgnored private var reloads = 0
  @ObservationIgnored private let maxReloads = 2
  @ObservationIgnored private weak var viewer: AnyObject?
  @ObservationIgnored private var externalPlaybackObservation: NSKeyValueObservation?

  init(
    url: URL?,
    dashURL: URL? = nil,
    fallbackURL: URL? = nil,
    recoverPlaylist: @escaping @Sendable (URL, URL?, URL?) async -> RedditVideoPlaylistRecovery.RecoveredSource? = { hls, dash, fallback in
      await RedditVideoPlaylistRecovery.recover(hlsURL: hls, dashURL: dash, fallbackURL: fallback)
    },
  ) {
    self.url = url
    self.dashURL = dashURL
    self.fallbackURL = fallbackURL
    self.recoverPlaylist = recoverPlaylist
  }

  @MainActor
  @discardableResult
  func reload(onItemReplaced: (@MainActor () -> Void)? = nil) -> Bool {
    guard let player, let url else { return false }

    if recoveryTask != nil {
      if let onItemReplaced {
        pendingReloadCallbacks.append(onItemReplaced)
      }
      return true
    }

    guard reloads < maxReloads else { return false }
    reloads += 1
    isReadyToPlay = false
    itemFailed = false

    if !attemptedRecovery, RedditVideoPlaylistRecovery.isRedditHLSPlaylist(url) {
      attemptedRecovery = true
      if let onItemReplaced {
        pendingReloadCallbacks.append(onItemReplaced)
      }
      let dashURL = dashURL
      let fallbackURL = fallbackURL
      let recover = recoverPlaylist
      recoveryTask = Task { @MainActor [weak self] in
        let replacement = await recover(url, dashURL, fallbackURL)
        guard let self, !Task.isCancelled, let player = self.player else { return }
        self.recoveryTask = nil
        let callbacks = self.pendingReloadCallbacks
        self.pendingReloadCallbacks = []
        self.recoveredSource = replacement
        let shouldPlay = player.timeControlStatus != .paused || player.rate > 0
        if let replacement {
          let (item, delegate) = RedditVideoPlaylistRecovery.makePlayerItem(for: replacement)
          self.resourceLoaderDelegate = delegate
          player.replaceCurrentItem(with: item)
        } else {
          self.resourceLoaderDelegate = nil
          player.replaceCurrentItem(with: AVPlayerItem(url: url))
        }
        self.observeCurrentItem()
        if shouldPlay {
          player.play()
        }
        callbacks.forEach { $0() }
      }
      return true
    }

    if case .manifest = recoveredSource, let fallbackURL {
      recoveredSource = .directURL(fallbackURL)
      resourceLoaderDelegate = nil
      player.replaceCurrentItem(with: AVPlayerItem(url: fallbackURL))
    } else if let recoveredSource {
      let (item, delegate) = RedditVideoPlaylistRecovery.makePlayerItem(for: recoveredSource)
      resourceLoaderDelegate = delegate
      player.replaceCurrentItem(with: item)
    } else {
      resourceLoaderDelegate = nil
      player.replaceCurrentItem(with: AVPlayerItem(url: url))
    }
    observeCurrentItem()
    onItemReplaced?()
    return true
  }

  @MainActor
  func retry(onItemReplaced: (@MainActor () -> Void)? = nil) {
    recoveryTask?.cancel()
    recoveryTask = nil
    pendingReloadCallbacks = []
    reloads = 0
    attemptedRecovery = false
    recoveredSource = nil
    resourceLoaderDelegate = nil
    reload(onItemReplaced: onItemReplaced)
  }

  func beginViewing(_ viewer: AnyObject) {
    self.viewer = viewer
    player?.preventsDisplaySleepDuringVideoPlayback = true
    applyBufferLimit()
  }

  func endViewing(_ viewer: AnyObject) {
    guard self.viewer === viewer else { return }
    self.viewer = nil
    player?.preventsDisplaySleepDuringVideoPlayback = false
    applyBufferLimit()
  }

  @MainActor
  func takeBack() {
    (viewer as? LightBoxVideo)?.deactivate()
  }

  private func applyBufferLimit() {
    guard let player = _player else { return }
    player.currentItem?.preferredForwardBufferDuration = viewer != nil || player.isExternalPlaybackActive ? 0 : 20
  }

  var hasFailed: Bool {
    _player?.status == .failed || _player?.currentItem?.status == .failed
  }

  var gaveUp: Bool {
    itemFailed && reloads >= maxReloads && recoveryTask == nil
  }

  private func observeCurrentItem() {
    applyBufferLimit()
    statusObservation = _player?.currentItem?.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
      let ready = item.status == .readyToPlay
      let failed = item.status == .failed
      Task { @MainActor [weak self] in
        self?.isReadyToPlay = ready
        self?.itemFailed = failed
      }
    }
  }

  deinit {
    recoveryTask?.cancel()
    statusObservation?.invalidate()
    externalPlaybackObservation?.invalidate()
    _player?.pause()
    _player?.replaceCurrentItem(with: nil)
  }
}

struct SharedVideo: Equatable {
  static func == (lhs: SharedVideo, rhs: SharedVideo) -> Bool {
    lhs.url == rhs.url && lhs.size == rhs.size && lhs.dashURL == rhs.dashURL && lhs.fallbackURL == rhs.fallbackURL
  }

  var url: URL
  var size: MediaSize?
  var posterURL: URL?
  var dashURL: URL?
  var fallbackURL: URL?

  static func get(url: URL, size: MediaSize?, posterURL: URL? = nil, dashURL: URL? = nil, fallbackURL: URL? = nil) -> SharedVideo {
    SharedVideo(url: url, size: size, posterURL: posterURL, dashURL: dashURL, fallbackURL: fallbackURL)
  }

  init(url: URL, size: MediaSize?, posterURL: URL? = nil, dashURL: URL? = nil, fallbackURL: URL? = nil) {
    self.url = url
    self.size = size
    self.posterURL = posterURL
    self.dashURL = dashURL
    self.fallbackURL = fallbackURL
  }
}

final class VideoObserverBag {
  private var tokens: [NSObjectProtocol] = []
  func set(_ newTokens: [NSObjectProtocol]) {
    removeAll()
    tokens = newTokens
  }

  func removeAll() {
    tokens.forEach { NotificationCenter.default.removeObserver($0) }
    tokens = []
  }

  deinit { removeAll() }
}

struct VideoPlayerPost: View, Equatable {
  static func == (lhs: VideoPlayerPost, rhs: VideoPlayerPost) -> Bool {
    lhs.url == rhs.url && lhs.sharedVideo == rhs.sharedVideo && lhs.contentWidth == rhs.contentWidth && lhs.compact == rhs.compact && lhs.cornerRadius == rhs.cornerRadius && lhs.maxMediaHeightScreenPercentage == rhs.maxMediaHeightScreenPercentage
  }

  var sharedVideo: SharedVideo?
  var compact = false
  var contentWidth: CGFloat
  var url: URL
  var size: MediaSize?
  var maxMediaHeightScreenPercentage: MediaHeightLimit
  var cornerRadius: CGFloat = 12
  var lightboxPost: LightBoxPost
  var feedPost: PostHelioData?
  @State private var lightbox: LightBoxTimeline?
  @Environment(\.feedPostsSource) private var feed
  @Environment(\.lightBoxPresenter) private var presenter
  @Environment(\.screenAccount) private var account
  @Environment(\.lightBoxPostEntity) private var entity
  @Environment(\.discussionState) private var discussionState
  @Environment(\.navPlace) private var navPlace
  @Environment(\.windowMetrics) private var windowMetrics

  private var inLightbox: Bool {
    lightbox != nil || presenter?.isShowing(holder) == true
  }

  @Default(.VideoDefSettings) private var videoDefSettings
  @Environment(\.scenePhase) private var scenePhase
  @State private var observerBag = VideoObserverBag()
  @State private var isVisible = false
  @State private var inBackground = false
  @State private var isSettling = false
  @State private var systemAutoplay = UIAccessibility.isVideoAutoplayEnabled
  @State private var holder: VideoPlayerHolder

  static let settlingSeconds = 5

  private var isCovered: Bool {
    presenter?.timeline != nil && !isSettling
  }

  private var isHidden: Bool {
    inBackground || isCovered
  }

  private var autoPlayVideos: Bool {
    videoDefSettings.autoPlay && systemAutoplay
  }

  private var loopVideos: Bool {
    videoDefSettings.loop
  }

  private func open(_ sharedVideo: SharedVideo) {
    var post = lightboxPost
    post.entity = post.entity ?? entity
    let own = post.pages([.video(sharedVideo, holder: holder)])
    var timeline = LightBoxTimeline.around(feedPost, in: feed, own: own, start: 0)
    timeline.place = navPlace
    timeline.account = account
    timeline.discussionState = discussionState
    if let presenter {
      presenter.timeline = timeline
    } else {
      lightbox = timeline
    }
  }

  init(cachedVideo: SharedVideo?, markAsSeen: (() async -> Void)?, compact: Bool = false, contentWidth: CGFloat, url: URL, maxMediaHeightScreenPercentage: MediaHeightLimit, cornerRadius: CGFloat = 12, lightboxPost: LightBoxPost? = nil, feedPost: PostHelioData? = nil) {
    self.sharedVideo = cachedVideo
    self.compact = compact
    self.contentWidth = contentWidth
    self.url = url
    self.size = cachedVideo?.size
    self.maxMediaHeightScreenPercentage = maxMediaHeightScreenPercentage
    self.cornerRadius = cornerRadius
    self.lightboxPost = lightboxPost ?? LightBoxPost(key: "opened", markAsSeen: markAsSeen)
    self.feedPost = feedPost
    _holder = State(initialValue: VideoPlayerHolder(url: cachedVideo != nil ? url : nil, dashURL: cachedVideo?.dashURL, fallbackURL: cachedVideo?.fallbackURL))
  }

  var body: some View {
    let propHeight = (size ?? .square).height(fittingWidth: contentWidth)
    let finalHeight = maxMediaHeightScreenPercentage.height(propHeight, windowHeight: windowMetrics.size.height)

    if let sharedVideo, let player = holder.player {
      ZStack {
        Group {
          if isVisible, !inLightbox {
            InlinePlayerLayer(player: player)
          } else {
            Color.clear
          }
        }
        .frame(width: compact ? scaledCompactModeThumbSize() : contentWidth, height: compact ? scaledCompactModeThumbSize() : CGFloat(finalHeight))
        .accessibilityIgnoresInvertColors()
        .overlay {
          if !holder.isReadyToPlay, let posterURL = sharedVideo.posterURL {
            URLImage(url: posterURL, hideErrorOverlay: true)
              .allowsHitTesting(false)
          }
        }
        .clipped()
        .fixedSize()
        .mask(RR(cornerRadius, Color.black))
        .allowsHitTesting(false)
        .overlay(
          Color.clear
            .contentShape(Rectangle())
            .onTapGesture { open(sharedVideo) }
            .accessibilityElement()
            .accessibilityLabel(lightboxPost.title.map { Text("\($0), video") } ?? Text("Video"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { open(sharedVideo) },
        )

        Image(systemName: "play.fill").foregroundStyle(.white.opacity(0.75)).fontSize(32).shadow(color: .black.opacity(0.45), radius: 12, y: 8).opacity(autoPlayVideos || holder.gaveUp ? 0 : 1).allowsHitTesting(false)

        if holder.gaveUp {
          Button {
            holder.retry { [weak player] in
              guard let player else { return }
              itemReplaced(player)
            }
          } label: {
            Label("Retry", systemImage: "arrow.clockwise")
              .fontSize(15, .semibold)
          }
          .buttonStyle(.glass)
          .accessibilityHint("Couldn't play this video")
        }
      }
      .onAppear {
        isVisible = true
        inBackground = scenePhase == .background
        isSettling = presenter?.timeline != nil
        observePlayback(player)
        if holder.hasFailed {
          reload(player)
        }
        autoplay(player)
      }
      .onChange(of: holder.itemFailed) { _, failed in
        if failed, isVisible {
          reload(player)
        }
      }
      .onChange(of: scenePhase) { oldPhase, newPhase in
        inBackground = newPhase == .background
        if inBackground {
          pauseUnlessWatched(player)
        } else if newPhase == .active || oldPhase == .background {
          if holder.hasFailed {
            reload(player)
          }
          reconcileAutoplay(player)
        }
      }
      .onChange(of: PictureInPicture.shared.isPlaying(player) || holder.isOnAirPlay) { _, watched in
        if !watched, isHidden {
          pauseUnlessWatched(player)
        }
      }
      .task(id: isSettling) {
        var played = 0
        while isSettling {
          guard await (try? Task.sleep(for: .seconds(1))) != nil else { return }
          if player.timeControlStatus == .playing {
            played += 1
          }
          if played == Self.settlingSeconds {
            isSettling = false
          }
        }
      }
      .onChange(of: presenter?.timeline == nil) { _, closed in
        if closed {
          isSettling = false
        }
      }
      .onChange(of: isCovered) { _, covered in
        if covered {
          pauseUnlessWatched(player)
        } else if isVisible, !isWatchedElsewhere(player) {
          autoplay(player)
        }
      }
      .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.videoAutoplayStatusDidChangeNotification)) { _ in
        reconcileAutoplay(player)
      }
      .onDisappear {
        isVisible = false
        removeObserver()
        guard !inLightbox, !PictureInPicture.shared.isPlaying(player) else { return }
        player.pause()
        player.seek(to: .zero)
      }
      .onChange(of: inLightbox) { _, open in
        guard !open, !PictureInPicture.shared.isPlaying(player) else { return }
        if !player.isExternalPlaybackActive {
          holder.takeBack()
        }
        player.volume = 0
        if autoPlayVideos, isVisible {
          autoplay(player)
        } else {
          player.pause()
          player.seek(to: .zero)
        }
      }
      .fullScreenCover(item: $lightbox) { lightbox in
        LightBoxImage(pages: lightbox.pages, i: lightbox.start, reveal: lightbox.reveal, place: lightbox.place)
      }
    }
  }

  func reconcileAutoplay(_ player: AVPlayer) {
    let systemEnabled = UIAccessibility.isVideoAutoplayEnabled
    if systemAutoplay != systemEnabled {
      systemAutoplay = systemEnabled
    }
    guard isVisible, !inLightbox, !PictureInPicture.shared.isPlaying(player) else { return }
    if videoDefSettings.autoPlay, systemEnabled {
      autoplay(player)
    } else {
      player.pause()
    }
  }

  private func isWatchedElsewhere(_ player: AVPlayer) -> Bool {
    PictureInPicture.shared.isPlaying(player) || player.isExternalPlaybackActive
  }

  private func pauseUnlessWatched(_ player: AVPlayer) {
    guard !inLightbox, !isWatchedElsewhere(player) else { return }
    player.pause()
  }

  private func autoplay(_ player: AVPlayer) {
    guard !inLightbox, autoPlayVideos, !isHidden || isWatchedElsewhere(player) else { return }
    player.play()
  }

  func reload(_ player: AVPlayer) {
    _ = holder.reload {
      itemReplaced(player)
    }
  }

  private func itemReplaced(_ player: AVPlayer) {
    guard isVisible else { return }
    observePlayback(player)
    guard !inLightbox else { return }
    if isHidden {
      pauseUnlessWatched(player)
    }
    autoplay(player)
  }

  func observePlayback(_ player: AVPlayer) {
    let center = NotificationCenter.default
    let item = player.currentItem
    let loop = loopVideos
    player.actionAtItemEnd = loop ? .none : .pause
    observerBag.set([
      center.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { _ in
        if loop {
          player.seek(to: .zero)
        }
      },
      center.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { _ in
        reload(player)
      },
      center.addObserver(forName: .AVPlayerItemPlaybackStalled, object: item, queue: .main) { _ in
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
          if player.currentItem === item, player.timeControlStatus == .waitingToPlayAtSpecifiedRate {
            reload(player)
          }
        }
      },
    ])
  }

  func removeObserver() {
    observerBag.removeAll()
  }
}

final class PlayerLayerHostView: UIView {
  override class var layerClass: AnyClass {
    AVPlayerLayer.self
  }

  var playerLayer: AVPlayerLayer {
    layer as! AVPlayerLayer
  }
}

struct InlinePlayerLayer: UIViewRepresentable {
  let player: AVPlayer
  var gravity: AVLayerVideoGravity = .resizeAspectFill

  func makeUIView(context: Context) -> PlayerLayerHostView {
    let view = PlayerLayerHostView()
    view.playerLayer.player = player
    view.playerLayer.videoGravity = gravity
    return view
  }

  func updateUIView(_ view: PlayerLayerHostView, context: Context) {
    if view.playerLayer.player !== player {
      view.playerLayer.player = player
    }
    view.playerLayer.videoGravity = gravity
  }

  static func dismantleUIView(_ view: PlayerLayerHostView, coordinator: ()) {
    view.playerLayer.player = nil
  }
}

@Observable
final class PictureInPicture {
  static let shared = PictureInPicture()
  private var holder: VideoPlayerHolder?
  @ObservationIgnored private var owner: AnyObject?
  @ObservationIgnored var fullscreenPlayers = 0

  func isPlaying(_ player: AVPlayer?) -> Bool {
    player != nil && holder?.player === player
  }

  func begin(_ holder: VideoPlayerHolder, owner: AnyObject) {
    self.holder = holder
    self.owner = owner
  }

  func end(_ owner: AnyObject) {
    guard self.owner === owner else { return }
    holder?.player?.volume = 0
    holder = nil
    self.owner = nil
    if Defaults[.VideoDefSettings].pauseBGAudioOnFullscreen, fullscreenPlayers == 0 {
      scheduleAudioMixing(true)
    }
  }
}
