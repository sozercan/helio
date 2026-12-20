import Foundation

struct SettingsSearchResult: Identifiable {
  let panel: Router.NavDest.Setting
  let id: String
  let title: String
  let icon: String?
  private let terms: [String]

  private init(_ panel: Router.NavDest.Setting, _ label: String, icon: String? = nil, aliases: [String] = []) {
    self.panel = panel
    self.icon = icon
    id = label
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
    .init(.general, "Use default browser", aliases: ["Open web links in the default browser"]),
    .init(.general, "Open YouTube externally", aliases: ["Open Youtube Videos Externally"]),
    .init(.general, "Haptic feedback"),
    .init(.general, "Lock Helio", aliases: ["Face ID", "Touch ID"]),
    .init(.general, "Inbox notifications"),
    .init(.general, "Show subscriptions in Spotlight"),
    .init(.webExtensions, "Web extensions", aliases: ["Extensions"]),
    .init(.themeGallery, "Themes", aliases: ["More Themes"]),
    .init(.appearance, "Dark Background"),
    .init(.appearance, "Text Size"),
    .init(.credentials, "Sign in with Reddit"),
    .init(.credentials, "Use an Existing API Key"),
    .init(.credentials, "Sync credentials", aliases: ["iCloud"]),
    .init(.feeds, "Launch feed", aliases: ["Default Launch Feed"]),
    .init(.feeds, "Restore reading session"),
    .init(.feeds, "Default post sort", aliases: ["Default post sorting"]),
    .init(.feeds, "Default search sort", aliases: ["Default search sorting"]),
    .init(.feeds, "Save sort per subreddit"),
    .init(.feeds, "Mark as read when previewing media", aliases: ["Read on preview media"]),
    .init(.feeds, "Mark as read on scroll", aliases: ["Read on scroll"]),
    .init(.feeds, "Hide read posts"),
    .init(.feeds, "Floating post actions"),
    .init(.feeds, "Posts per load", aliases: ["Loading limit"]),
    .init(.comments, "Default comment sort", aliases: ["Comments Sorting"]),
    .init(.comments, "Collapse AutoModerator", aliases: ["Collapse AutoModerator comments"]),
    .init(.comments, "Jump button", aliases: ["Comment skipper button", "Jump button mode", "Threads", "New Comments", "Original Poster"]),
    .init(.comments, "Save sort per post", aliases: ["Save comment sort per post"]),
    .init(.media, "Live Text", aliases: ["Live Text Analyzer"]),
    .init(.media, "Loop videos"),
    .init(.media, "Autoplay videos (muted)"),
    .init(.media, "Mute full-screen videos", aliases: ["Default mute fullscreen videos"]),
    .init(.media, "Pause other audio in full screen", aliases: ["Pause background audio on fullscreen"]),
    .init(.media, "Blur in opened posts", aliases: ["Blur NSFW in opened posts"]),
    .init(.media, "Blur in feeds", aliases: ["Blur NSFW"]),
    .init(.media, "Open media from feed"),
    .init(.media, "Maximum media height", aliases: ["Max Posts Image Height"]),
    .init(.gestures, "Swipe anywhere to go back", aliases: ["Navigation everywhere"]),
    .init(.commentSwipe, "Comment swipes", aliases: ["Comments Swipe Settings"]),
    .init(.postSwipe, "Post swipes", aliases: ["Posts swipe settings"]),
    .init(.filteredSubreddits, "Temporary keywords"),
    .init(.filteredSubreddits, "Hide NSFW posts"),
    .init(.filteredSubreddits, "Hide spoilers"),
    .init(.storage, "Export Settings"),
    .init(.storage, "Import Settings"),
    .init(.storage, "Reset preferences"),
    .init(.storage, "Clear Cache"),
    .init(.storage, "Clear read history"),
    .init(.storage, "Local Favorites"),
    .init(.about, "About Helio"),
    .init(.faq, "FAQ"),
    .init(.help, "Report a Bug"),
    .init(.help, "Export Redacted Diagnostics"),
  ]

  var category: Self? {
    Self.categories.first { $0.panel == (panel.parent ?? panel) }
  }

  func path(swipeAnywhere: Bool) -> [Router.NavDest] {
    guard let parent = panel.parent else { return [.setting(panel)] }
    if parent == .gestures, swipeAnywhere {
      return [.setting(parent)]
    }
    return [.setting(parent), .setting(panel)]
  }

  static func matching(_ query: String, supportsCredentialSync: Bool = true, supportsLiveText: Bool = true, supportsAppLock: Bool = true, showsDarkBackground: Bool = true) -> [Self] {
    let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
    return all.filter { item in
      if item.id == "Sync credentials", !supportsCredentialSync {
        return false
      }
      if item.id == "Live Text", !supportsLiveText {
        return false
      }
      if item.id == "Lock Helio", !supportsAppLock {
        return false
      }
      if item.id == "Dark Background", !showsDarkBackground {
        return false
      }
      return words.allSatisfy { word in item.terms.contains { $0.localizedStandardContains(word) } }
    }
  }
}
