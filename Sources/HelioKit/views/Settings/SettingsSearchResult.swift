import SwiftUI

enum SettingID: Hashable {
  case panel(Route.Setting)
  case defaultBrowser
  case openYouTubeExternally
  case hapticFeedback
  case appLock
  case inboxNotifications
  case showSubscriptionsInSpotlight
  case darkBackground
  case textSize
  case signIn
  case existingAPIKey
  case syncCredentials
  case launchFeed
  case restoreReadingSession
  case defaultPostSort
  case defaultSearchSort
  case saveSortPerSubreddit
  case markReadOnPreview
  case markReadOnScroll
  case hideReadPosts
  case floatingPostActions
  case postsPerLoad
  case defaultCommentSort
  case suggestedCommentSort
  case collapseAutoModerator
  case jumpButton
  case saveSortPerPost
  case liveText
  case loopVideos
  case autoplayVideos
  case muteFullScreenVideos
  case pauseOtherAudio
  case blurInOpenedPosts
  case blurInFeeds
  case openMediaFromFeed
  case maximumMediaHeight
  case swipeAnywhere
  case temporaryKeywords
  case hideNSFW
  case hideSpoilers
  case exportSettings
  case importSettings
  case resetPreferences
  case clearCache
  case clearReadHistory
  case localFavorites
  case reportBug
  case exportDiagnostics
}

extension View {
  func settingID(_ id: SettingID) -> some View {
    self.id(id)
  }
}

struct SettingsSearchResult: Identifiable {
  let panel: Route.Setting
  let id: SettingID
  let title: String
  let icon: String?
  private let terms: [String]

  private init(_ panel: Route.Setting, _ label: String, icon: String? = nil, aliases: [String] = []) {
    self.init(panel, .panel(panel), label, icon: icon, aliases: aliases)
  }

  private init(_ panel: Route.Setting, _ id: SettingID, _ label: String, icon: String? = nil, aliases: [String] = []) {
    self.panel = panel
    self.icon = icon
    self.id = id
    title = Self.localized(label)
    terms = [label, title] + aliases + aliases.map(Self.localized)
  }

  private static func localized(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: nil, table: nil)
  }

  static let app: [Self] = [
    .init(.general, "General", icon: "gearshape"),
    .init(.appearance, "Appearance", icon: "circle.lefthalf.filled", aliases: ["Light", "System", "Dark"]),
    .init(.credentials, "Accounts", icon: "person.crop.circle", aliases: ["Credentials"]),
  ]

  static let reading: [Self] = [
    .init(.feeds, "Feeds & Posts", icon: "newspaper", aliases: ["Behavior"]),
    .init(.comments, "Comments", icon: "bubble.left.and.bubble.right", aliases: ["Behavior"]),
    .init(.media, "Media", icon: "photo", aliases: ["Behavior"]),
    .init(.gestures, "Gestures", icon: "hand.draw", aliases: ["Behavior"]),
    .init(.filteredSubreddits, "Filters", icon: "line.3.horizontal.decrease.circle"),
  ]

  static let more: [Self] = [
    .init(.storage, "Data & Storage", icon: "internaldrive"),
    .init(.help, "Help & About", icon: "questionmark.circle"),
  ]

  static let categories = app + reading + more

  static let all: [Self] = categories + [
    .init(.general, .defaultBrowser, "Use default browser", aliases: ["Open web links in the default browser"]),
    .init(.general, .openYouTubeExternally, "Open YouTube externally", aliases: ["Open Youtube Videos Externally"]),
    .init(.general, .hapticFeedback, "Haptic feedback"),
    .init(.general, .appLock, "Lock Helio", aliases: ["Face ID", "Touch ID"]),
    .init(.general, .inboxNotifications, "Inbox notifications"),
    .init(.general, .showSubscriptionsInSpotlight, "Show subscriptions in Spotlight"),
    .init(.webExtensions, "Web extensions", aliases: ["Extensions"]),
    .init(.themeGallery, "Themes", aliases: ["More Themes"]),
    .init(.appearance, .darkBackground, "Dark Background"),
    .init(.appearance, .textSize, "Text Size"),
    .init(.credentials, .signIn, "Sign in with Reddit"),
    .init(.credentials, .existingAPIKey, "Use an Existing API Key"),
    .init(.credentials, .syncCredentials, "Sync credentials", aliases: ["iCloud"]),
    .init(.feeds, .launchFeed, "Launch feed", aliases: ["Default Launch Feed"]),
    .init(.feeds, .restoreReadingSession, "Restore reading session"),
    .init(.feeds, .defaultPostSort, "Default post sort", aliases: ["Default post sorting"]),
    .init(.feeds, .defaultSearchSort, "Default search sort", aliases: ["Default search sorting"]),
    .init(.feeds, .saveSortPerSubreddit, "Save sort per subreddit"),
    .init(.feeds, .markReadOnPreview, "Mark as read when previewing media", aliases: ["Read on preview media"]),
    .init(.feeds, .markReadOnScroll, "Mark as read on scroll", aliases: ["Read on scroll"]),
    .init(.feeds, .hideReadPosts, "Hide read posts"),
    .init(.feeds, .floatingPostActions, "Floating post actions"),
    .init(.feeds, .postsPerLoad, "Posts per load", aliases: ["Loading limit"]),
    .init(.comments, .defaultCommentSort, "Default comment sort", aliases: ["Comments Sorting"]),
    .init(.comments, .suggestedCommentSort, "Use suggested sort", aliases: ["Suggested comment sort"]),
    .init(.comments, .collapseAutoModerator, "Collapse AutoModerator", aliases: ["Collapse AutoModerator comments"]),
    .init(.comments, .jumpButton, "Jump button", aliases: ["Comment skipper button", "Jump button mode", "Threads", "New Comments", "Original Poster"]),
    .init(.comments, .saveSortPerPost, "Save sort per post", aliases: ["Save comment sort per post"]),
    .init(.media, .liveText, "Live Text", aliases: ["Live Text Analyzer"]),
    .init(.media, .loopVideos, "Loop videos"),
    .init(.media, .autoplayVideos, "Autoplay videos (muted)"),
    .init(.media, .muteFullScreenVideos, "Mute full-screen videos", aliases: ["Default mute fullscreen videos"]),
    .init(.media, .pauseOtherAudio, "Pause other audio in full screen", aliases: ["Pause background audio on fullscreen"]),
    .init(.media, .blurInOpenedPosts, "Blur in opened posts", aliases: ["Blur NSFW in opened posts"]),
    .init(.media, .blurInFeeds, "Blur in feeds", aliases: ["Blur NSFW"]),
    .init(.media, .openMediaFromFeed, "Open media from feed"),
    .init(.media, .maximumMediaHeight, "Maximum media height", aliases: ["Max Posts Image Height"]),
    .init(.gestures, .swipeAnywhere, "Swipe anywhere to go back", aliases: ["Navigation everywhere"]),
    .init(.commentSwipe, "Comment swipes", aliases: ["Comments Swipe Settings"]),
    .init(.postSwipe, "Post swipes", aliases: ["Posts swipe settings"]),
    .init(.filteredSubreddits, .temporaryKeywords, "Temporary keywords"),
    .init(.filteredSubreddits, .hideNSFW, "Hide NSFW posts"),
    .init(.filteredSubreddits, .hideSpoilers, "Hide spoilers"),
    .init(.storage, .exportSettings, "Export Settings"),
    .init(.storage, .importSettings, "Import Settings"),
    .init(.storage, .resetPreferences, "Reset preferences"),
    .init(.storage, .clearCache, "Clear Cache"),
    .init(.storage, .clearReadHistory, "Clear read history"),
    .init(.storage, .localFavorites, "Local Favorites"),
    .init(.about, "About Helio"),
    .init(.faq, "FAQ"),
    .init(.help, .reportBug, "Report a Bug"),
    .init(.help, .exportDiagnostics, "Export Redacted Diagnostics"),
  ]

  var category: Self? {
    Self.categories.first { $0.panel == (panel.parent ?? panel) }
  }

  func path(swipeAnywhere: Bool) -> [NavEntry] {
    guard let parent = panel.parent else { return [.setting(panel)] }
    if parent == .gestures, swipeAnywhere {
      return [.setting(parent)]
    }
    return [.setting(parent), .setting(panel)]
  }

  static func matching(_ query: String, supportsCredentialSync: Bool = true, supportsLiveText: Bool = true, supportsAppLock: Bool = true, showsDarkBackground: Bool = true) -> [Self] {
    let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
    return all.filter { item in
      if item.id == .syncCredentials, !supportsCredentialSync {
        return false
      }
      if item.id == .liveText, !supportsLiveText {
        return false
      }
      if item.id == .appLock, !supportsAppLock {
        return false
      }
      if item.id == .darkBackground, !showsDarkBackground {
        return false
      }
      return words.allSatisfy { word in item.terms.contains { $0.localizedStandardContains(word) } }
    }
  }
}
