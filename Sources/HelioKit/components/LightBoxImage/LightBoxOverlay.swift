import Defaults
import NukeUI
import SwiftUI

struct LightBoxOverlay: View {
  let postTitle: String
  let badgeKit: BadgeKit
  let avatarImageRequest: ImageRequest?
  var entity: Post?
  var opacity: CGFloat
  var safeArea = EdgeInsets()
  var closeEdge: HorizontalEdge = .trailing
  var navColumn: Router.Column?
  var img: ImgExtracted?
  var gallery: [ImgExtracted] = []
  var video: LightBoxVideo?
  var index: Int
  var count: Int
  var scrubber: (any MediaScrubbable)?
  @Binding var loading: Bool
  @Environment(\.dismiss) var dismiss
  @Binding var done: Bool
  @Binding var doneNote: String?
  @Environment(\.useTheme) private var selectedTheme
  @Environment(\.nav) private var nav
  @State private var shareTask: Task<Void, Never>?

  private var controlInset: CGFloat {
    max(safeArea.leading, safeArea.trailing)
  }

  var body: some View {
    VStack(alignment: .leading) {
      VStack(alignment: .leading, spacing: 8) {
        Text(postTitle)
          .fontSize(20, .semibold)
          .allowsHitTesting(false)
        BadgeView(avatarRequest: avatarImageRequest, saved: false, usernameColor: nil, author: badgeKit.author, userFlair: badgeKit.userFlair, userFlairEmojis: badgeKit.userFlairEmojis, created: badgeKit.created, avatarURL: nil, theme: selectedTheme.postLinks.theme.badge)
      }
      .padding(.leading, safeArea.leading + (closeEdge == .leading ? 4 : 0))
      .padding(.trailing, safeArea.trailing + (closeEdge == .trailing ? 56 : 0))

      Spacer()

      if count > 1 {
        Text("\(index + 1)/\(count)")
          .fontSize(16, .semibold)
          .accessibilityLabel("Image \(index + 1) of \(count)")
          .padding(.horizontal, 12)
          .padding(.vertical, 8)
          .background(Capsule(style: .continuous).fill(.regularMaterial))
          .frame(maxWidth: .infinity)
          .padding(.horizontal, controlInset)
          .allowsHitTesting(false)
      }

      if let scrubber {
        MediaProgressBar(scrubber: scrubber)
          .padding(.horizontal, 12 + controlInset)
          .padding(.bottom, 8)
      }

      ViewThatFits(in: .horizontal) {
        controlRow
          .padding(.horizontal, controlInset)
        controlStack
          .padding(.horizontal, controlInset)
        controlStack
          .padding(.leading, safeArea.leading)
          .padding(.trailing, safeArea.trailing)
      }
      .environment(\.colorScheme, .dark)
      .compositingGroup()
      .frame(maxWidth: .infinity)
    }
    .multilineTextAlignment(.leading)
    .foregroundColor(.white)
    .padding(.horizontal, 12)
    .padding(.bottom, 32)
    .padding(.top, 64)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(
      VStack(spacing: 0) {
        Rectangle()
          .fill(LinearGradient(
            gradient: Gradient(stops: [
              .init(color: Color.black.opacity(1), location: 0),
              .init(color: Color.black.opacity(0), location: 1),
            ]),
            startPoint: .top,
            endPoint: .bottom,
          ))
          .frame(height: 150)
        Spacer()
        Rectangle()
          .fill(LinearGradient(
            gradient: Gradient(stops: [
              .init(color: Color.black.opacity(1), location: 0),
              .init(color: Color.black.opacity(0), location: 1),
            ]),
            startPoint: .bottom,
            endPoint: .top,
          ))
          .frame(height: 150)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .allowsHitTesting(false),
    )
    .compositingGroup()
    .opacity(opacity)
    .allowsHitTesting(opacity != 0)
  }

  private var controlRow: some View {
    HStack(spacing: 12) {
      voteGroup
      actionButtons
    }
    .padding(.leading, entity?.data == nil ? 0 : 8)
    .glassEffect(.regular, in: Capsule(style: .continuous))
  }

  private var controlStack: some View {
    VStack(spacing: 8) {
      if entity?.data != nil {
        HStack(spacing: 12) { voteGroup }
          .padding(.horizontal, 8)
          .frame(minHeight: 56)
          .glassEffect(.regular, in: Capsule(style: .continuous))
      }
      HStack(spacing: 12) { actionButtons }
        .glassEffect(.regular, in: Capsule(style: .continuous))
    }
  }

  @ViewBuilder
  private var voteGroup: some View {
    if let entity, let data = entity.data {
      VotesCluster(votesKit: data.votesKit, voteAction: entity.vote, vertical: false, showUpVoteRatio: false)
        .environment(\.glassVoteButtons, true)
      Button {
        openComments(entity)
      } label: {
        HStack(spacing: 4) {
          Image(systemName: "bubble.left")
          Text(formatBigNumber(data.num_comments))
        }
        .fontSize(17)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("\(data.num_comments) comments")
      .accessibilityHint("Opens the post")
    }
  }

  private func openComments(_ post: Post) {
    dismiss()
    let top = nav.activeRouter.fullPath.last.flatMap(ReadingSessionStore.postReference(for:))
    guard top?.postID != post.id else { return }
    nav.to(.reddit(.post(post)), from: navColumn)
  }

  @ViewBuilder
  private var actionButtons: some View {
    if let video {
      if !video.failed {
        LightBoxVideoButtons(video: video, loading: $loading, done: $done)
      }
    } else if let img {
      LightBoxButton(icon: "square.and.arrow.down", label: "Save Image") {
        withAnimation(spring) {
          loading = true
        }
        let imageURL = img.url
        Task {
          let saved = await saveImage(imageURL)
          withAnimation(spring) {
            if saved {
              done = true
            } else {
              loading = false
            }
          }
        }
      }
      if gallery.count > 1 {
        LightBoxButton(icon: "square.and.arrow.down.on.square", label: String(localized: "Save All \(gallery.count) Images")) {
          withAnimation(spring) {
            loading = true
          }
          let urls = gallery.map(\.url)
          Task {
            let saved = await saveImages(urls)
            withAnimation(spring) {
              if saved == urls.count {
                done = true
              } else if saved > 0 {
                let note = String(localized: "Saved \(saved) of \(urls.count) images")
                doneNote = note
                done = true
                UIAccessibility.post(notification: .announcement, argument: note)
              } else {
                loading = false
              }
            }
          }
        }
      }
      LightBoxButton(icon: "square.and.arrow.up", label: "Share Image") {
        shareTask?.cancel()
        let window = nav.window ?? UIApplication.shared.firstKeyWindow
        let imageURL = img.url
        shareTask = Task { [weak window] in
          guard let data = await downloadOriginalImageData(url: imageURL), !Task.isCancelled else { return }
          let fileURL = await Task.detached(priority: .userInitiated) {
            writeTemporaryShareFile(data: data, sourceURL: imageURL)
          }.value
          guard !Task.isCancelled, let window else {
            if let fileURL {
              try? FileManager.default.removeItem(at: fileURL)
            }
            return
          }
          if let fileURL {
            ShareUtils.shareFile(fileURL, in: window, deleteOnComplete: true)
          } else {
            let utType = OriginalMediaFormat.detectedUTType(for: data, fallbackURL: imageURL)
            if utType != .gif, let uiimg = UIImage(data: data) {
              ShareUtils.shareImage(uiimg, in: window)
            }
          }
        }
      }
      .contentShape(Circle())
      .onDisappear { shareTask?.cancel() }
    }
  }
}

private struct LightBoxVideoButtons: View {
  let video: LightBoxVideo
  @Binding var loading: Bool
  @Binding var done: Bool
  @Environment(\.nav) private var nav
  @State private var exportTask: Task<Void, Never>?

  private func speedLabel(_ rate: Float) -> String {
    rate == floor(rate) ? "\(Int(rate))×" : "\(rate)×"
  }

  var body: some View {
    LightBoxButton(icon: video.isPlaying ? "pause.fill" : "play.fill", label: video.isPlaying ? "Pause" : "Play") {
      video.togglePlayback()
    }
    LightBoxButton(icon: video.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", label: video.isMuted ? "Unmute" : "Mute") {
      video.isMuted.toggle()
    }
    Menu {
      Section("Playback Speed") {
        ForEach(LightBoxVideo.supportedRates, id: \.self) { rate in
          Button {
            video.playbackRate = rate
          } label: {
            if video.playbackRate == rate {
              Label(speedLabel(rate), systemImage: "checkmark")
            } else {
              Text(speedLabel(rate))
            }
          }
        }
      }
      Section("Export") {
        Button("Save Video", systemImage: "square.and.arrow.down") {
          withAnimation(spring) {
            loading = true
          }
          exportTask?.cancel()
          exportTask = Task {
            let saved = await VideoExporter.saveVideoToPhotos(
              url: video.videoURL,
              dashURL: video.dashURL,
              fallbackURL: video.fallbackURL,
            )
            guard !Task.isCancelled else { return }
            withAnimation(spring) {
              if saved {
                done = true
              } else {
                loading = false
              }
            }
          }
        }
        Button("Share Video", systemImage: "square.and.arrow.up") {
          exportTask?.cancel()
          let window = nav.window ?? UIApplication.shared.firstKeyWindow
          withAnimation(spring) {
            loading = true
          }
          exportTask = Task { [weak window] in
            let fileURL = await VideoExporter.exportToTemporaryMP4(
              url: video.videoURL,
              dashURL: video.dashURL,
              fallbackURL: video.fallbackURL,
            )
            guard !Task.isCancelled else {
              if let fileURL {
                try? FileManager.default.removeItem(at: fileURL)
              }
              return
            }
            withAnimation(spring) {
              loading = false
            }
            if let fileURL {
              if let window {
                ShareUtils.shareFile(fileURL, in: window, deleteOnComplete: true)
              } else {
                try? FileManager.default.removeItem(at: fileURL)
              }
            }
          }
        }
      }
    } label: {
      Image(systemName: "ellipsis.circle")
        .font(.system(size: 20, weight: .semibold))
        .frame(width: 48, height: 48)
        .background(Circle().fill(.ultraThinMaterial))
        .accessibilityLabel("Video Options")
    }
    .buttonStyle(.plain)
    .onDisappear {
      exportTask?.cancel()
      if loading {
        loading = false
      }
    }
    if video.canPictureInPicture {
      LightBoxButton(icon: "pip.enter", label: "Picture in Picture") {
        video.startPictureInPicture()
      }
    }
  }
}
