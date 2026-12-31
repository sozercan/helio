import Defaults
import HelioCore
import NukeUI
import SwiftUI
import VisionKit

private let SPACING = 24.0

struct LightBoxImage: View {
  var pages: [LightBoxPage]
  var i: Int
  private let doLiveText = ImageAnalyzer.isSupported && Defaults[.BehaviorDefSettings].doLiveText
  var reveal: ((String) -> Void)?
  var place: NavPlace
  @State private var revealedFeedID: String?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.windowMetrics) private var windowMetrics
  @Environment(\.nav) private var nav
  @State private var discussion: ViewerDiscussion
  @State private var prefersDiscussion: Bool?
  @State private var replies = ReplyModalInstance()
  @State private var appearBlack = false
  @State private var appearContent = false
  @State private var dragOffset: CGSize?
  @State private var drag: CGSize = .zero
  @State private var xPos: CGFloat = 0
  @State private var dragAxis: Axis?
  @State private var activeIndex = 0
  @State private var loading = false
  @State private var done = false
  @State private var doneNote: String?
  @State private var showOverlay = true
  @State private var zoomedPages = LightBoxZoomState()
  @State private var media: LightBoxMediaStore
  @State private var scrubIndex: Int?
  @State private var pageWidth: CGFloat = .screenW
  @State private var containerSpan: ClosedRange<CGFloat> = 0 ... .screenW
  @State private var topInset: CGFloat = 0
  @State private var seenPosts: Set<String> = []
  @GestureState private var dragging = false

  init(pages: [LightBoxPage], i: Int, reveal: ((String) -> Void)? = nil, place: NavPlace, discussionState: ScreenState? = nil, showsDiscussion: Bool = false) {
    self.pages = pages
    self.i = i
    self.reveal = reveal
    self.place = place
    _discussion = State(initialValue: ViewerDiscussion(post: pages.indices.contains(i) ? pages[i].post.entity?.identity : nil, state: discussionState))
    _prefersDiscussion = State(initialValue: showsDiscussion ? true : nil)
    _revealedFeedID = State(initialValue: pages.indices.contains(i) ? pages[i].post.feedID : nil)
    _media = State(initialValue: LightBoxMediaStore(pages: pages))
    _activeIndex = State(initialValue: i)
  }

  init(postTitle: String? = nil, badgeKit: BadgeKit? = nil, avatarImageRequest: ImageRequest? = nil, markAsSeen: (() async -> Void)? = nil, i: Int, imagesArr: [ImgExtracted]) {
    let post = LightBoxPost(key: "", title: postTitle, badgeKit: badgeKit, avatarImageRequest: avatarImageRequest, markAsSeen: markAsSeen)
    self.init(pages: post.pages(imagesArr), i: i, place: .posts(.feed))
  }

  private enum Axis {
    case horizontal
    case vertical
    case scrub
  }

  private func hold(_ event: LightBoxScrub) {
    switch event {
    case .began:
      guard let scrubber = media.scrubber(at: activeIndex), scrubber.begin() else { return }
      scrubIndex = activeIndex
      if !showOverlay {
        toggleOverlay()
      }
    case let .moved(translation):
      if let scrubIndex {
        media.scrubber(at: scrubIndex)?.update(translation: translation, width: pageWidth)
      }
    case .ended:
      endScrub()
    }
  }

  private func markSeen(_ index: Int) {
    guard pages.indices.contains(index) else { return }
    let page = pages[index]
    guard let markAsSeen = page.post.markAsSeen, seenPosts.insert(page.post.key).inserted else { return }
    Task(priority: .background) { await markAsSeen() }
  }

  private func endScrub() {
    if let scrubIndex {
      media.scrubber(at: scrubIndex)?.end()
    }
    scrubIndex = nil
    if dragAxis == .scrub {
      dragOffset = nil
      dragAxis = nil
    }
  }

  func toggleOverlay() {
    withAnimation(.easeOut(duration: 0.2)) {
      showOverlay.toggle()
    }
  }

  func close() {
    withAnimation(.easeOut) {
      appearBlack = false
    }
    dismiss()
  }

  func page(to index: Int) {
    let index = min(pages.count - 1, max(0, index))
    guard index != activeIndex else { return }
    activeIndex = index
    withAnimation(motionAware(spring)) {
      xPos = -(CGFloat(index) * (pageWidth + SPACING))
    }
  }

  private func zoomBinding(for index: Int) -> Binding<Bool> {
    Binding(
      get: { zoomedPages.isZoomed(at: index) },
      set: { zoomedPages.setZoomed($0, at: index) },
    )
  }

  @ViewBuilder
  private func pageContent(_ index: Int, _ page: LightBoxPage) -> some View {
    let onSwipe: ((Int) -> Void)? = pages.count > 1 ? { self.page(to: index + $0) } : nil
    switch page.media {
    case let .image(img):
      LightBoxElementView(el: img, width: pageWidth, label: page.post.title, onTap: toggleOverlay, onSwipe: onSwipe, onHold: img.url.isGIF ? hold : nil, doLiveText: doLiveText, showOverlay: showOverlay, liveText: doLiveText ? media.liveText(index) : nil, gifScrubber: img.url.isGIF ? media.gif(index) : nil, isZoomed: zoomBinding(for: index))
    case let .video(video, _):
      if let player = media.video(index, onPictureInPictureStart: close) {
        LightBoxVideoPage(video: player, holder: player.holder, width: pageWidth, posterURL: video.posterURL, label: page.post.title, selected: index == activeIndex, onTap: toggleOverlay, onSwipe: onSwipe, onHold: hold)
      }
    }
  }

  @ViewBuilder
  private func pageView(_ index: Int, selectedScale: CGFloat) -> some View {
    let selected = index == activeIndex
    let page = pages[index]
    if abs(index - activeIndex) <= 1 {
      pageContent(index, page)
        .allowsHitTesting(selected)
        .accessibilityHidden(!selected)
        .accessibilityValue(page.count > 1 ? "\(page.index + 1) of \(page.count)" : "")
        .modifier(LightBoxPaging(pages: pages.count, page: { self.page(to: activeIndex + $0) }))
        .scaleEffect(!selected ? 1 : selectedScale)
        .blur(radius: selected && loading ? 24 : 0)
        .offset(x: !selected ? 0 : dragAxis == .vertical ? drag.width : 0, y: !selected ? 0 : dragAxis == .vertical ? drag.height : 0)
    } else {
      Color.clear
        .frame(width: pageWidth)
        .accessibilityHidden(true)
    }
  }

  private var overlayInsets: EdgeInsets {
    let content = windowMetrics.contentFrame
    return EdgeInsets(top: topInset, leading: max(0, content.minX - containerSpan.lowerBound), bottom: 0, trailing: max(0, containerSpan.upperBound - content.maxX))
  }

  private var closeEdge: HorizontalEdge {
    windowMetrics.usesVerticalBar && !windowMetrics.isWide ? .leading : .trailing
  }

  @ViewBuilder
  private func infoOverlay(opacity: CGFloat) -> some View {
    if pages.indices.contains(activeIndex), let postTitle = pages[activeIndex].post.title, let badgeKit = pages[activeIndex].post.badgeKit {
      let page = pages[activeIndex]
      let gallery = page.count > 1 ? pages.filter { $0.post.key == page.post.key }.compactMap(\.media.image) : []
      let liveText = doLiveText ? media.liveText(activeIndex) : nil
      LightBoxOverlay(postKey: page.post.key, postTitle: postTitle, badgeKit: badgeKit, avatarImageRequest: page.post.avatarImageRequest, entity: page.post.entity, opacity: liveText?.highlighted == true ? 0 : opacity, safeArea: overlayInsets, navPlace: place, img: page.media.image, liveText: liveText, gallery: gallery, video: media.video(activeIndex, onPictureInPictureStart: close), index: page.index, count: page.count, scrubber: media.scrubber(at: activeIndex), loading: $loading, done: $done, doneNote: $doneNote)
    }
  }

  private func closeButton(opacity: CGFloat) -> some View {
    Button(action: close) {
      Label("Close", systemImage: "xmark")
        .labelStyle(.iconOnly)
        .fontSize(17, .semibold)
        .frame(width: 44, height: 44)
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .foregroundStyle(.white)
    .glassEffect(.regular.interactive(), in: Circle())
    .keyboardShortcut(.cancelAction)
    .padding(.horizontal, 16)
    .padding(.top, 8)
    .opacity(opacity)
    .allowsHitTesting(opacity != 0)
  }

  private var selectedPost: Post? {
    pages.indices.contains(activeIndex) ? pages[activeIndex].post.entity : nil
  }

  var body: some View {
    let laptop = windowMetrics.duoPosture == .laptop
    let canSplit = selectedPost != nil && DuoDivision(frame: windowMetrics.contentFrame, division: windowMetrics.divisionFrame, active: windowMetrics.divisionActive) != nil
    let paired = canSplit && (prefersDiscussion ?? laptop)
    DuoPair(enabled: paired) { split in
      viewer
        .overlay(alignment: closeEdge == .leading ? .topTrailing : .topLeading) {
          if canSplit, showOverlay {
            Button(split == nil ? "Post and Comments" : "Full Screen", systemImage: split == nil ? "rectangle.split.2x1" : "arrow.up.left.and.arrow.down.right") {
              prefersDiscussion = split == nil
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
            .foregroundStyle(.white)
            .padding()
          }
        }
    } second: { split in
      if let post = selectedPost {
        VStack(spacing: 0) {
          if split.stacked {
            laptopControls
          }
          NavigationStack {
            PostView(post: post, subreddit: post.subreddit, state: discussion.state(for: post.identity))
              .environment(\.duoShowsSource, post.data?.selftext?.isEmpty != false && post.data?.poll_data == nil)
              .environment(\.duoShowsMedia, true)
              .environment(\.navPlace, place)
              .ignoresPaneHingeInsets()
              .id(post.identity)
          }
          .columnContentWidth()
        }
        .onChange(of: nav.activeRouter.fullPath) { dismiss() }
        .onChange(of: nav.activeTab) { dismiss() }
      }
    }
    .background(.black)
    .replyModalPresenter()
    .environment(\.replyModal, replies)
  }

  @ViewBuilder
  private var laptopControls: some View {
    if let video = media.video(activeIndex) {
      HStack {
        LightBoxButton(icon: video.isPlaying ? "pause.fill" : "play.fill", label: video.isPlaying ? "Pause" : "Play") { video.togglePlayback() }
        MediaProgressBar(scrubber: video)
        LightBoxButton(icon: video.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", label: video.isMuted ? "Unmute Video" : "Mute Video") { video.isMuted.toggle() }
      }
      .foregroundStyle(.white)
      .padding(.horizontal)
      .padding(.vertical, 6)
    } else if pages[activeIndex].count > 1 {
      let key = pages[activeIndex].post.key
      ScrollViewReader { proxy in
        ScrollView(.horizontal) {
          LazyHStack(spacing: 8) {
            ForEach(pages.indices.filter { pages[$0].post.key == key }, id: \.self) { index in
              if let image = pages[index].media.image {
                Button { page(to: index) } label: {
                  LazyImageOpt(request: image.request) { result in
                    result.image?.resizable().scaledToFill()
                  }
                  .frame(width: 48, height: 48)
                  .clipShape(.rect(cornerRadius: 8))
                  .overlay {
                    if activeIndex == index {
                      RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor, lineWidth: 2)
                    }
                  }
                }
                .id(index)
                .accessibilityLabel("Image \(pages[index].index + 1) of \(pages[index].count)")
                .accessibilityAddTraits(activeIndex == index ? .isSelected : [])
              }
            }
          }.padding(.horizontal)
        }
        .frame(height: 60)
        .onChange(of: activeIndex, initial: true) { proxy.scrollTo(activeIndex, anchor: .center) }
      }
    }
  }

  private var viewer: some View {
    GeometryReader { geometry in
      let frame = geometry.frame(in: .global)
      lightbox
        .onChange(of: geometry.size.width, initial: true) { _, width in pageWidth = width }
        .onChange(of: frame.minX ... frame.maxX, initial: true) { _, span in containerSpan = span }
    }
    .clipped()
    .ignoresSafeArea()
    .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { topInset = $0 }
    .overlay(alignment: closeEdge == .leading ? .topLeading : .topTrailing) {
      let interpolate = interpolatorBuilder([0, 100], value: abs(drag.height))
      closeButton(opacity: !appearContent || !showOverlay ? 0 : interpolate([1, 0], false))
    }
    .onChange(of: activeIndex) { _, index in
      zoomedPages.activePageDidChange(to: index)
      markSeen(index)
      media.show(index)
      if let feedID = pages[index].post.feedID, feedID != revealedFeedID {
        revealedFeedID = feedID
        reveal?(feedID)
      }
    }
    .onAppear { media.show(activeIndex) }
    .onDisappear { media.releaseAll() }
  }

  @ViewBuilder
  private var lightbox: some View {
    let interpolate = interpolatorBuilder([0, 100], value: abs(drag.height))
    let selectedScale = interpolate([1, 0.9], true)
    HStack(spacing: SPACING) {
      ForEach(pages.indices, id: \.self) { index in
        pageView(index, selectedScale: selectedScale)
      }
    }
    .fixedSize(horizontal: true, vertical: false)
    .offset(x: xPos + (dragAxis == .horizontal ? drag.width : 0))
    .frame(maxWidth: pageWidth, maxHeight: .infinity, alignment: .leading)
    .highPriorityGesture(
      zoomedPages.isZoomed(at: activeIndex)
        ? nil
        : DragGesture(minimumDistance: 20)
        .updating($dragging) { _, dragging, _ in dragging = true }
        .onChanged { val in
          if dragAxis == nil || dragOffset == nil {
            dragOffset = val.translation
            if scrubIndex != nil {
              dragAxis = .scrub
            } else if abs(val.predictedEndTranslation.width) > abs(val.predictedEndTranslation.height) {
              dragAxis = .horizontal
            } else if abs(val.predictedEndTranslation.width) < abs(val.predictedEndTranslation.height) {
              dragAxis = .vertical
            }
          }

          if dragAxis == .scrub {
            return
          } else if let dragAxis, let dragOffset {
            var transaction = Transaction()
            transaction.isContinuous = true
            transaction.animation = .interpolatingSpring(stiffness: 1000, damping: 100, initialVelocity: 0)

            var endPos = val.translation
            if dragAxis == .horizontal {
              endPos.height = 0
            }
            withTransaction(transaction) {
              drag = endPos - dragOffset
            }
          }
        }
        .onEnded { val in
          if dragAxis == .scrub {
            dragOffset = nil
            dragAxis = nil
          } else if dragAxis == .horizontal {
            let predictedEnd = val.predictedEndTranslation.width - (dragOffset?.width ?? 0)
            drag = .zero
            xPos += val.translation.width - (dragOffset?.width ?? 0)
            dragOffset = nil
            let threshold = min(pageWidth / 2, 200)
            let newActiveIndex = min(pages.count - 1, max(0, activeIndex + (predictedEnd < -threshold ? 1 : predictedEnd > threshold ? -1 : 0)))
            let finalXPos = -(CGFloat(newActiveIndex) * (pageWidth + SPACING))
            let distance = abs(finalXPos - xPos)
            activeIndex = newActiveIndex
            var initialVel = distance > 0 ? abs(predictedEnd / distance) : 0
            initialVel = initialVel < 3.75 ? 0 : initialVel * 2
            withAnimation(motionAware(.interpolatingSpring(stiffness: 150, damping: 17, initialVelocity: initialVel))) {
              xPos = finalXPos
              dragAxis = nil
            }
          } else {
            let shouldClose = abs(val.translation.width) > 100 || abs(val.translation.height) > 100

            if shouldClose {
              withAnimation(.easeOut) {
                appearBlack = false
              }
            }
            withAnimation(motionAware(.interpolatingSpring(stiffness: 200, damping: 20, initialVelocity: 0))) {
              drag = .zero
              dragAxis = nil
              if shouldClose {
                dismiss()
              }
            }
          }
        },
    )
    .onChange(of: dragging) { _, dragging in
      guard !dragging, dragAxis == .scrub else { return }
      dragOffset = nil
      dragAxis = nil
    }
    .overlay { infoOverlay(opacity: !showOverlay ? 0 : interpolate([1, 0], false)) }
    .background(
      !appearBlack
        ? nil
        : Color.black
        .opacity(interpolate([1, 0], false))
        .allowsHitTesting(false)
        .transition(.opacity),
    )
    .overlay {
      if loading || done {
        ZStack {
          if done {
            VStack(spacing: 8) {
              Image(systemName: "checkmark.circle.fill")
                .fontSize(40)
              if let doneNote {
                Text(doneNote)
                  .fontSize(15, .semibold)
              }
            }
            .transition(.scaleAndBlur)
          } else {
            ProgressView()
              .transition(.scaleAndBlur)
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.25))
      }
    }
    .ignoresSafeArea(edges: .all)
    .compositingGroup()
    .opacity(appearContent ? 1 : 0)
    .accessibilityAction(.escape) { close() }
    .onChange(of: done) { val in
      if val {
        doThisAfter(doneNote == nil ? 0.5 : 2) {
          withAnimation(spring) {
            done = false
            loading = false
            doneNote = nil
          }
        }
      }
    }
    .onChange(of: pageWidth) {
      endScrub()
      drag = .zero
      dragOffset = nil
      dragAxis = nil
      xPos = -CGFloat(activeIndex) * (pageWidth + SPACING)
    }
    .onAppear {
      xPos = -CGFloat(activeIndex) * (pageWidth + SPACING)
      markSeen(activeIndex)
      doThisAfter(0.0) {
        withAnimation(.easeOut) {
          appearContent = true
          appearBlack = true
        }
      }
    }
    .coversWindow(.viewer)
    .transition(.opacity)
  }
}

final class ViewerDiscussion {
  private var screens: [ThingID: ScreenState] = [:]

  init(post: ThingID?, state: ScreenState?) {
    if let post, let state {
      screens[post] = state
    }
  }

  func state(for id: ThingID) -> ScreenState {
    if let screen = screens[id] {
      return screen
    }
    let screen = ScreenState()
    screens[id] = screen
    return screen
  }
}

struct LightBoxZoomState: Equatable {
  private(set) var zoomedPages: Set<Int> = []

  func isZoomed(at index: Int) -> Bool {
    zoomedPages.contains(index)
  }

  mutating func setZoomed(_ zoomed: Bool, at index: Int) {
    if zoomed {
      zoomedPages.insert(index)
    } else {
      zoomedPages.remove(index)
    }
  }

  mutating func activePageDidChange(to index: Int) {
    zoomedPages = zoomedPages.intersection([index])
  }
}

@MainActor
final class LightBoxMediaStore {
  private let pages: [LightBoxPage]
  private var liveTexts: [Int: LightBoxLiveText] = [:]
  private var gifs: [Int: GIFScrubber] = [:]
  private var videos: [Int: LightBoxVideo] = [:]
  private var shown: Int?

  init(pages: [LightBoxPage]) {
    self.pages = pages
  }

  func liveText(_ index: Int) -> LightBoxLiveText? {
    let page = pages[index]
    guard page.post.title != nil, page.post.badgeKit != nil, let image = page.media.image, !image.url.isGIF else { return nil }
    if let existing = liveTexts[index] {
      return existing
    }
    let liveText = LightBoxLiveText()
    liveTexts[index] = liveText
    return liveText
  }

  func gif(_ index: Int) -> GIFScrubber {
    if let gif = gifs[index] {
      return gif
    }
    let gif = GIFScrubber()
    gifs[index] = gif
    return gif
  }

  func video(_ index: Int, onPictureInPictureStart: (() -> Void)? = nil) -> LightBoxVideo? {
    guard pages.indices.contains(index), case let .video(video, holder) = pages[index].media else { return nil }
    let player = videos[index] ?? LightBoxVideo(video: video, holder: holder)
    videos[index] = player
    if let onPictureInPictureStart {
      player.onPictureInPictureStart = onPictureInPictureStart
    }
    return player
  }

  func scrubber(at index: Int) -> (any MediaScrubbable)? {
    guard pages.indices.contains(index) else { return nil }
    switch pages[index].media {
    case let .image(img): return img.url.isGIF ? gif(index) : nil
    case .video: return video(index)
    }
  }

  func show(_ index: Int) {
    if shown != index {
      video(index)?.activate()
      if let shown {
        videos[shown]?.deactivate()
      }
      shown = index
    }
    for (other, player) in videos where abs(other - index) > 1 {
      player.release()
      videos[other] = nil
    }
    for other in liveTexts.keys where abs(other - index) > 1 {
      liveTexts[other] = nil
    }
    for other in gifs.keys where abs(other - index) > 1 {
      gifs[other] = nil
    }
  }

  func releaseAll() {
    videos.values.forEach { $0.release() }
    videos = [:]
    shown = nil
  }
}

private struct LightBoxPaging: ViewModifier {
  var pages: Int
  var page: (Int) -> Void

  func body(content: Content) -> some View {
    if pages > 1 {
      content.accessibilityAdjustableAction { direction in
        switch direction {
        case .increment: page(1)
        case .decrement: page(-1)
        @unknown default: break
        }
      }
    } else {
      content
    }
  }
}
