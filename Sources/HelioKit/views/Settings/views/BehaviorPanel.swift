import Defaults
import SwiftUI
import VisionKit

struct BehaviorPanel: View {
  @Environment(\.nav) private var nav
  @Default(.BehaviorDefSettings) var behaviorDefSettings
  @Default(.PostLinkDefSettings) var postLinkDefSettings
  @Default(.PostPageDefSettings) var postPageDefSettings
  @Default(.CommentLinkDefSettings) var commentLinkDefSettings
  @Default(.CommentsSectionDefSettings) var commentsSectionDefSettings
  @Default(.SubredditFeedDefSettings) var subredditFeedDefSettings
  @Default(.GeneralDefSettings) var generalDefSettings
  @Default(.VideoDefSettings) var videoDefSettings

  @Environment(\.useTheme) private var theme
  @State private var imageAnalyzerSupport: Bool = true
  var body: some View {
    List {
      Group {
        Section("General") {
          Toggle("Open Youtube Videos Externally", isOn: $behaviorDefSettings.openYoutubeApp)
          Toggle("Haptic feedback", isOn: $behaviorDefSettings.haptics)
          #if !os(macOS)
            let auth_type = Biometrics().biometricType()
            Toggle("Lock Helio With \(auth_type)", isOn: $generalDefSettings.useAuth)
          #endif

          VStack {
            Toggle("Live Text Analyzer", isOn: $behaviorDefSettings.doLiveText)
              .disabled(!imageAnalyzerSupport)
              .onAppear {
                imageAnalyzerSupport = ImageAnalyzer.isSupported
                if !ImageAnalyzer.isSupported {
                  behaviorDefSettings.doLiveText = false
                }
              }

            if !imageAnalyzerSupport {
              HStack {
                Text("Your iPhone does not support Live Text :(")
                  .fontSize(12)
                  .foregroundStyle(Color.secondaryText)
                Spacer()
              }
            }
          }

          Picker("Default Launch Feed", selection: $behaviorDefSettings.preferenceDefaultFeed) {
            Text("Home").tag("home")
            Text("For You").tag(forYouKeyword)
            Text("Popular").tag("popular")
            Text("All").tag("all")
            Text("Subscription List").tag("subList")
          }
          .pickerStyle(DefaultPickerStyle())

          Toggle("Restore reading session", isOn: $behaviorDefSettings.restoreReadingSession)
            .onChange(of: behaviorDefSettings.restoreReadingSession) { _, enabled in
              if enabled {
                if let accountID = generalDefSettings.redditCredentialSelectedID,
                   let snapshot = nav.currentSessionSnapshot(for: accountID)
                {
                  ReadingSessionStore.save(feedName: snapshot.feedName, accountID: accountID, openPost: snapshot.openPost)
                }
              } else {
                ReadingSessionStore.clearAll()
              }
            }

          WSNavigationLink(.setting(.filteredSubreddits), "Filters")
        }

        InboxNotificationsSection()

        Section {
          Toggle("Show subscriptions in Spotlight", isOn: Binding(get: { Defaults[.indexSubredditsInSpotlight] }, set: { enabled in
            Defaults[.indexSubredditsInSpotlight] = enabled
            SpotlightSync.shared.refreshFromStore()
          }))
        } footer: {
          Text("Lets you find your subscribed subreddits from Spotlight search. The index stays on this device.")
        }

        Section {
          LabeledSlider(label: "Loading limit", value: Binding(get: { CGFloat(subredditFeedDefSettings.chunkLoadSize) }, set: { val in subredditFeedDefSettings.chunkLoadSize = Int(val) }), range: 15 ... 100, disablePadding: true)
        } footer: {
          Text("Sets how many posts to load per chunk (loads more on scroll)")
        }

        Section {
          Toggle("Navigation everywhere", isOn: $behaviorDefSettings.enableSwipeAnywhere)
        } footer: {
          Text("This will allow you to do go back by swiping anywhere in the screen, but will disable post and comments swipe gestures.")
            .padding(.bottom)
        }

        Section("Posts") {
          WSNavigationLink(.setting(.postSwipe), "Posts swipe settings")
          Toggle("Loop videos", isOn: $videoDefSettings.loop)
          Toggle("Autoplay videos (muted)", isOn: $videoDefSettings.autoPlay)
          Toggle("Default mute fullscreen videos", isOn: $videoDefSettings.mute)
          Toggle("Pause background audio on fullscreen", isOn: $videoDefSettings.pauseBGAudioOnFullscreen)
          Toggle("Read on preview media", isOn: $postLinkDefSettings.lightboxReadsPost)
          Toggle("Read on scroll", isOn: $postLinkDefSettings.readOnScroll)
          Toggle("Hide read posts", isOn: $postLinkDefSettings.hideOnRead)
          Toggle("Blur NSFW in opened posts", isOn: $postPageDefSettings.blurNSFW)
          Toggle("Floating post actions", isOn: $postPageDefSettings.floatingActions)
          Toggle("Blur NSFW", isOn: $postLinkDefSettings.blurNSFW)
          Toggle("Save sort per subreddit", isOn: $subredditFeedDefSettings.perSubredditSort)
          Toggle("Open media from feed", isOn: $postLinkDefSettings.isMediaTappable)

          FeedSortMenu(sorting: $subredditFeedDefSettings.preferredSort, title: "Default post sorting")
          FeedSortMenu(sorting: $subredditFeedDefSettings.preferredSearchSort, title: "Default search sorting")

          VStack(alignment: .leading) {
            HStack {
              Text("Max Posts Image Height")
              Spacer()
              let height = postLinkDefSettings.mediaHeightForSlider
              Text(height == PostLinkDefSettings.mediaHeightRange.upperBound ? "Original" : "\(Int(height))%")
                .opacity(0.6)
            }
            Slider(value: $postLinkDefSettings.mediaHeightForSlider, in: PostLinkDefSettings.mediaHeightRange, step: 10)
          }
        }
        .themedListSection()

        Section("Comments") {
          WSNavigationLink(.setting(.commentSwipe), "Comments Swipe Settings")

          Picker("Comments Sorting", selection: $commentsSectionDefSettings.preferredSort) {
            ForEach(CommentSortOption.allCases, id: \.self) { val in
              Label(val.rawVal.id.capitalized, systemImage: val.rawVal.icon)
            }
          }

          Toggle("Collapse AutoModerator comments", isOn: $commentsSectionDefSettings.collapseAutoModerator)
          Toggle("Comment skipper button", isOn: $commentsSectionDefSettings.commentSkipper)
          if commentsSectionDefSettings.commentSkipper {
            Picker("Jump button mode", selection: $commentsSectionDefSettings.commentSkipperMode) {
              ForEach(CommentSkipperMode.allCases) { mode in
                Text(mode.label).tag(mode)
              }
            }
          }
          Toggle("Save comment sort per post", isOn: $postPageDefSettings.perPostSort)
        }
      }
      .themedListSection()
    }
    .themedListBG(theme.lists.bg)
    .navigationTitle("Behavior")
    .navigationBarTitleDisplayMode(.inline)
  }
}
