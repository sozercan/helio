import NukeUI
import SwiftUI

struct LightBoxOverlay: View {
  let postKey: String
  let postTitle: String
  let badgeKit: BadgeKit
  let avatarImageRequest: ImageRequest?
  var entity: Post?
  var opacity: CGFloat
  var safeArea = EdgeInsets()
  var navPlace: NavPlace
  var img: ImgExtracted?
  var liveText: LightBoxLiveText?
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
  @Environment(\.screenAccount) private var account
  @State private var shareTask: Task<Void, Never>?
  @State private var expanded = false

  private var controlInset: CGFloat {
    max(safeArea.leading, safeArea.trailing)
  }

  private var overlayTheme: HelioTheme {
    var theme = selectedTheme
    let white = ColorSchemes(light: ThemeColor(hex: "FFFFFF"), dark: ThemeColor(hex: "FFFFFF"))
    theme.postLinks.theme.badge.authorText.color = white
    theme.postLinks.theme.badge.statsText.color = white
    theme.posts.badge.scoreText = white
    return theme
  }

  var body: some View {
    let theme = overlayTheme
    VStack(spacing: 0) {
      titleCard(theme: theme.postLinks.theme.badge)
        .frame(maxWidth: 440)
        .padding(.leading, safeArea.leading + 68)
        .padding(.trailing, safeArea.trailing + 68)
        .padding(.top, safeArea.top + 8)
        .layoutPriority(1)

      Spacer(minLength: 16)

      VStack(spacing: 12) {
        if let scrubber {
          LightBoxProgressCapsule(scrubber: scrubber)
            .padding(.horizontal, 20 + controlInset)
        }

        HStack(spacing: 0) {
          Spacer(minLength: max(8, safeArea.leading))
          ViewThatFits(in: .horizontal) {
            controlRow
              .padding(.horizontal, 12)
            controlRow
            VStack(spacing: 8) { controlGroups }
          }
          .frame(maxWidth: 440)
          .layoutPriority(1)
          Spacer(minLength: max(8, safeArea.trailing))
        }
        .environment(\.useTheme, theme)
        .controlSize(.small)
      }
      .padding(.bottom, 32)
      .layoutPriority(1)
    }
    .environment(\.colorScheme, .dark)
    .foregroundStyle(.white)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .opacity(opacity)
    .allowsHitTesting(opacity != 0)
    .onChange(of: postKey) { expanded = false }
  }

  private var isSpoiler: Bool {
    entity?.data?.sensitivity.contains(.spoiler) == true
  }

  private func titleCard(theme: BadgeTheme) -> some View {
    VStack(spacing: 0) {
      if expanded {
        ViewThatFits(in: .vertical) {
          titleDetails(theme: theme)
          ScrollView { titleDetails(theme: theme) }
        }
      } else {
        titleButton
      }
    }
    .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
  }

  private var titleButton: some View {
    let created = Int(badgeKit.created)
    let byline = [isSpoiler ? Sensitivity.spoiler.label : nil, badgeKit.author.label, timeSince(created)]
    let position = String(localized: "\(index + 1) of \(count)")
    let spoken = [postTitle, isSpoiler ? Sensitivity.spoiler.label : nil, "u/\(badgeKit.author.label)", spokenTimeSince(created), count > 1 ? String(localized: "Image \(index + 1) of \(count)") : nil]
    return Button(action: toggleTitle) {
      VStack(spacing: 1) {
        Text(postTitle)
          .fontSize(15, .semibold)
        HStack(spacing: 0) {
          Text(byline.compactMap(\.self).joined(separator: " · "))
          if count > 1 {
            Text(verbatim: " · \(position)")
              .layoutPriority(1)
          }
        }
        .fontSize(12, .medium)
        .monospacedDigit()
      }
      .lineLimit(1)
      .padding(.horizontal, 18)
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(spoken.compactMap(\.self).joined(separator: ", "))
    .accessibilityValue("Collapsed")
  }

  private func titleDetails(theme: BadgeTheme) -> some View {
    VStack(spacing: 10) {
      Button(action: toggleTitle) {
        Text(postTitle)
          .fontSize(17, .semibold)
          .multilineTextAlignment(.center)
          .frame(maxWidth: .infinity)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityValue("Expanded")
      BadgeView(avatarRequest: avatarImageRequest, saved: false, usernameColor: nil, author: badgeKit.author, userFlair: badgeKit.userFlair, created: badgeKit.created, theme: theme, onOpenAuthor: { dismiss() })
        .environment(\.navPlace, navPlace)
        .id(postKey)
      if isSpoiler || count > 1 {
        HStack(spacing: 8) {
          if isSpoiler {
            Text(Sensitivity.spoiler.label)
              .padding(.horizontal, 8)
              .padding(.vertical, 2)
              .background(.white.opacity(0.2), in: Capsule())
          }
          if count > 1 {
            Text("\(index + 1) of \(count)")
              .accessibilityLabel("Image \(index + 1) of \(count)")
          }
        }
        .fontSize(13, .medium)
      }
    }
    .padding(16)
  }

  private func toggleTitle() {
    withAnimation(motionAware(spring)) { expanded.toggle() }
  }

  private var hasActions: Bool {
    video.map { !$0.failed } ?? (img != nil)
  }

  private var controlRow: some View {
    HStack(spacing: 0) {
      if entity?.data != nil, hasActions {
        voteCapsule
        Spacer(minLength: 8)
        actionCapsule
      } else {
        controlGroups
      }
    }
  }

  @ViewBuilder
  private var controlGroups: some View {
    if entity?.data != nil {
      voteCapsule
    }
    if hasActions {
      actionCapsule
    }
  }

  private var voteCapsule: some View {
    HStack(spacing: 0) { voteGroup }
      .modifier(LightBoxControlCapsule())
  }

  private var actionCapsule: some View {
    HStack(spacing: 0) { actionButtons }
      .modifier(LightBoxControlCapsule())
  }

  @ViewBuilder
  private var voteGroup: some View {
    if let entity, let data = entity.data {
      VotesCluster(votesKit: data.votesKit, voteAction: { await entity.vote($0, account: account?.credential) }, vertical: false, showUpVoteRatio: false)
        .environment(\.glassVoteButtons, true)
        .environment(\.votesOverMedia, true)
      Button {
        openComments(entity)
      } label: {
        HStack(spacing: 4) {
          Image(systemName: "bubble.left")
          Text(formatBigNumber(data.num_comments))
        }
        .fontSize(17)
        .padding(.horizontal, 8)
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
    guard nav.activeRouter.fullPath.last?.route.post?.id != post.identity else { return }
    nav.to(.post(post), from: navPlace)
  }

  @ViewBuilder
  private var actionButtons: some View {
    if let video {
      if !video.failed {
        LightBoxVideoButtons(video: video, loading: $loading, done: $done)
      }
    } else if let img {
      if let liveText, liveText.available {
        LightBoxButton(icon: "text.viewfinder", label: "Live Text") {
          liveText.highlight()
        }
      }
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
        LightBoxButton(icon: "square.and.arrow.down.on.square", label: "Save All \(gallery.count) Images") {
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

private struct LightBoxControlCapsule: ViewModifier {
  func body(content: Content) -> some View {
    content
      .padding(2)
      .glassEffect(.regular, in: Capsule())
  }
}

private struct LightBoxProgressCapsule: View {
  let scrubber: any MediaScrubbable

  var body: some View {
    if scrubber.position != nil {
      MediaProgressBar(scrubber: scrubber)
        .padding(.horizontal, 16)
        .glassEffect(.regular, in: Capsule())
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
    LightBoxButton(icon: video.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", label: video.isMuted ? "Unmute Video" : "Mute Video") {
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
        .frame(width: 44, height: 44)
        .contentShape(Circle())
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
