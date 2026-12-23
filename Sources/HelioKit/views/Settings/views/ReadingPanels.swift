import Defaults
import SwiftUI
import VisionKit

struct FeedsPanel: View {
  @Environment(\.nav) private var nav
  @Environment(\.useTheme) private var theme
  @Default(.BehaviorDefSettings) private var behavior
  @Default(.PostLinkDefSettings) private var post
  @Default(.PostPageDefSettings) private var page
  @Default(.SubredditFeedDefSettings) private var feed
  @Default(.GeneralDefSettings) private var general

  var body: some View {
    List {
      Group {
        Section("On launch") {
          Picker("Launch feed", selection: $behavior.preferenceDefaultFeed) {
            Text("Home").tag("home")
            Text("For You").tag(forYouKeyword)
            Text("Popular").tag("popular")
            Text("All").tag("all")
            Text("Subscription List").tag("subList")
          }
          .settingID(.launchFeed)

          Toggle("Restore reading session", isOn: $behavior.restoreReadingSession)
            .settingID(.restoreReadingSession)
            .onChange(of: behavior.restoreReadingSession) { _, enabled in
              if enabled {
                if let accountID = general.redditCredentialSelectedID,
                   let snapshot = nav.currentSessionSnapshot(for: accountID)
                {
                  ReadingSessionStore.save(feedName: snapshot.feedName, accountID: accountID, openPost: snapshot.openPost)
                }
              } else {
                ReadingSessionStore.clearAll()
              }
            }
        }
        Section {
          FeedSortMenu(sorting: $feed.preferredSort, title: "Default post sort")
            .settingID(.defaultPostSort)
          Toggle("Save sort per subreddit", isOn: $feed.perSubredditSort)
            .settingID(.saveSortPerSubreddit)
          SearchSortMenu(sorting: $feed.preferredSearchSort, title: "Default search sort")
            .settingID(.defaultSearchSort)
        } header: {
          Text("Sorting")
        } footer: {
          if feed.perSubredditSort {
            Text("Each subreddit remembers its last sort. Other feeds use your default.")
          }
        }
        Section("Reading") {
          Toggle("Mark as read on scroll", isOn: $post.readOnScroll)
            .settingID(.markReadOnScroll)
          Toggle("Mark as read when previewing media", isOn: $post.lightboxReadsPost)
            .settingID(.markReadOnPreview)
          Toggle("Hide read posts", isOn: $post.hideOnRead)
            .settingID(.hideReadPosts)
          Toggle("Floating post actions", isOn: $page.floatingActions)
            .settingID(.floatingPostActions)
        }
        Section {
          LabeledSlider(label: String(localized: "Posts per load"), value: Binding(get: { CGFloat(feed.chunkLoadSize) }, set: { feed.chunkLoadSize = Int($0) }), range: 15 ... 100, disablePadding: true)
            .settingID(.postsPerLoad)
        } header: {
          Text("Advanced")
        } footer: {
          Text("Helio loads the next batch as you scroll.")
        }
      }
      .themedListSection()
    }
    .themedListBG(theme.lists.bg)
    .navigationTitle("Feeds & Posts")
    .navigationBarTitleDisplayMode(.inline)
  }
}

struct CommentsPanel: View {
  @Environment(\.useTheme) private var theme
  @Default(.CommentsSectionDefSettings) private var comments
  @Default(.PostPageDefSettings) private var page

  var body: some View {
    List {
      Group {
        Section("Sorting") {
          Picker("Default comment sort", selection: $comments.preferredSort) {
            ForEach(CommentSortOption.allCases, id: \.self) { option in
              Label(option == .confidence ? String(localized: "Best") : option.rawVal.id.capitalized, systemImage: option.rawVal.icon)
            }
          }
          .settingID(.defaultCommentSort)
          Toggle("Save sort per post", isOn: $page.perPostSort)
            .settingID(.saveSortPerPost)
        }
        Section("Reading") {
          Picker("Jump button", selection: $comments.jumpButton) {
            ForEach(CommentSkipperMode.allCases) { mode in
              Text(mode.label).tag(mode)
            }
            Text("Off").tag(nil as CommentSkipperMode?)
          }
          .settingID(.jumpButton)
          Toggle("Collapse AutoModerator", isOn: $comments.collapseAutoModerator)
            .settingID(.collapseAutoModerator)
        }
      }
      .themedListSection()
    }
    .themedListBG(theme.lists.bg)
    .navigationTitle("Comments")
    .navigationBarTitleDisplayMode(.inline)
  }
}

struct MediaPanel: View {
  @Environment(\.useTheme) private var theme
  @Default(.VideoDefSettings) private var video
  @Default(.BehaviorDefSettings) private var behavior
  @Default(.PostLinkDefSettings) private var post
  @Default(.PostPageDefSettings) private var page

  var body: some View {
    List {
      Group {
        Section("Video") {
          Toggle("Autoplay videos (muted)", isOn: $video.autoPlay)
            .settingID(.autoplayVideos)
          Toggle("Loop videos", isOn: $video.loop)
            .settingID(.loopVideos)
          Toggle("Mute full-screen videos", isOn: $video.mute)
            .settingID(.muteFullScreenVideos)
          Toggle("Pause other audio in full screen", isOn: $video.pauseBGAudioOnFullscreen)
            .settingID(.pauseOtherAudio)
        }
        Section("Images & video") {
          Toggle("Open media from feed", isOn: $post.isMediaTappable)
            .settingID(.openMediaFromFeed)
          if ImageAnalyzer.isSupported {
            Toggle("Live Text", isOn: $behavior.doLiveText)
              .settingID(.liveText)
          }
          VStack(alignment: .leading) {
            HStack {
              Text("Maximum media height")
              Spacer()
              let height = post.mediaHeightForSlider
              Text(height == PostLinkDefSettings.mediaHeightRange.upperBound ? "Original" : "\(Int(height))%")
                .foregroundStyle(Color.secondaryText)
            }
            Slider(value: $post.mediaHeightForSlider, in: PostLinkDefSettings.mediaHeightRange, step: 10) { Text("Maximum media height") }
          }
          .settingID(.maximumMediaHeight)
        }
        Section("NSFW media") {
          Toggle("Blur in feeds", isOn: $post.blurNSFW)
            .settingID(.blurInFeeds)
          Toggle("Blur in opened posts", isOn: $page.blurNSFW)
            .settingID(.blurInOpenedPosts)
        }
      }
      .themedListSection()
    }
    .themedListBG(theme.lists.bg)
    .navigationTitle("Media")
    .navigationBarTitleDisplayMode(.inline)
  }
}

struct GesturesPanel: View {
  @Environment(\.useTheme) private var theme
  @Default(.BehaviorDefSettings) private var behavior

  var body: some View {
    List {
      Group {
        Section {
          Toggle("Swipe anywhere to go back", isOn: $behavior.enableSwipeAnywhere)
            .settingID(.swipeAnywhere)
        } header: {
          Text("Navigation")
        } footer: {
          if behavior.enableSwipeAnywhere {
            Text("Post and comment swipes are paused. Your choices are saved.")
          } else {
            Text("This replaces post and comment swipes with the back gesture.")
          }
        }
        Section("Swipe actions") {
          WSNavigationLink(.setting(.postSwipe), String(localized: "Post swipes"))
            .settingID(.panel(.postSwipe))
          WSNavigationLink(.setting(.commentSwipe), String(localized: "Comment swipes"))
            .settingID(.panel(.commentSwipe))
        }
        .disabled(behavior.enableSwipeAnywhere)
      }
      .themedListSection()
    }
    .themedListBG(theme.lists.bg)
    .navigationTitle("Gestures")
    .navigationBarTitleDisplayMode(.inline)
  }
}
