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
            Text("Home").tag(Feed?.some(.home))
            Text("For You").tag(Feed?.some(.forYou))
            Text("Popular").tag(Feed?.some(.popular))
            Text("All").tag(Feed?.some(.all))
            Text("Subscription List").tag(Feed?.none)
          }
          .id("Launch feed")

          Toggle("Restore reading session", isOn: $behavior.restoreReadingSession)
            .id("Restore reading session")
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
            .id("Default post sort")
          Toggle("Save sort per subreddit", isOn: $feed.perSubredditSort)
            .id("Save sort per subreddit")
          SearchSortMenu(sorting: $feed.preferredSearchSort, title: "Default search sort")
            .id("Default search sort")
        } header: {
          Text("Sorting")
        } footer: {
          if feed.perSubredditSort {
            Text("Each subreddit remembers its last sort. Other feeds use your default.")
          }
        }
        Section("Reading") {
          Toggle("Mark as read on scroll", isOn: $post.readOnScroll)
            .id("Mark as read on scroll")
          Toggle("Mark as read when previewing media", isOn: $post.lightboxReadsPost)
            .id("Mark as read when previewing media")
          Toggle("Hide read posts", isOn: $post.hideOnRead)
            .id("Hide read posts")
          Toggle("Floating post actions", isOn: $page.floatingActions)
            .id("Floating post actions")
        }
        Section {
          LabeledSlider(label: String(localized: "Posts per load"), value: Binding(get: { CGFloat(feed.chunkLoadSize) }, set: { feed.chunkLoadSize = Int($0) }), range: 15 ... 100, disablePadding: true)
            .id("Posts per load")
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
          .id("Default comment sort")
          Toggle("Save sort per post", isOn: $page.perPostSort)
            .id("Save sort per post")
        }
        Section("Reading") {
          Picker("Jump button", selection: $comments.jumpButton) {
            ForEach(CommentSkipperMode.allCases) { mode in
              Text(mode.label).tag(mode)
            }
            Text("Off").tag(nil as CommentSkipperMode?)
          }
          .id("Jump button")
          Toggle("Collapse AutoModerator", isOn: $comments.collapseAutoModerator)
            .id("Collapse AutoModerator")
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
            .id("Autoplay videos (muted)")
          Toggle("Loop videos", isOn: $video.loop)
            .id("Loop videos")
          Toggle("Mute full-screen videos", isOn: $video.mute)
            .id("Mute full-screen videos")
          Toggle("Pause other audio in full screen", isOn: $video.pauseBGAudioOnFullscreen)
            .id("Pause other audio in full screen")
        }
        Section("Images & video") {
          Toggle("Open media from feed", isOn: $post.isMediaTappable)
            .id("Open media from feed")
          if ImageAnalyzer.isSupported {
            Toggle("Live Text", isOn: $behavior.doLiveText)
              .id("Live Text")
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
          .id("Maximum media height")
        }
        Section("NSFW media") {
          Toggle("Blur in feeds", isOn: $post.blurNSFW)
            .id("Blur in feeds")
          Toggle("Blur in opened posts", isOn: $page.blurNSFW)
            .id("Blur in opened posts")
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
            .id("Swipe anywhere to go back")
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
            .id("Post swipes")
          WSNavigationLink(.setting(.commentSwipe), String(localized: "Comment swipes"))
            .id("Comment swipes")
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
