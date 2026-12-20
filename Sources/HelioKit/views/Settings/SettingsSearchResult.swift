import Foundation

struct SettingsSearchResult: Identifiable {
  let panel: Router.NavDest.Setting
  let id: String
  let title: String

  private init(_ panel: Router.NavDest.Setting, _ label: String) {
    self.panel = panel
    id = label
    title = Bundle.main.localizedString(forKey: id, value: nil, table: nil)
  }

  static let all = [
    SettingsSearchResult(.general, "General"),
    SettingsSearchResult(.behavior, "Behavior"),
    SettingsSearchResult(.appearance, "Appearance"),
    SettingsSearchResult(.credentials, "Credentials"),
    SettingsSearchResult(.webExtensions, "Extensions"),
    SettingsSearchResult(.faq, "FAQ"),
    SettingsSearchResult(.about, "About"),
    SettingsSearchResult(.credentials, "Sign in with Reddit"),
    SettingsSearchResult(.filteredSubreddits, "Filters"),
    SettingsSearchResult(.filteredSubreddits, "Temporary keywords"),
    SettingsSearchResult(.filteredSubreddits, "Hide NSFW posts"),
    SettingsSearchResult(.filteredSubreddits, "Hide spoilers"),
    SettingsSearchResult(.commentSwipe, "Comments Swipe Settings"),
    SettingsSearchResult(.postSwipe, "Posts swipe settings"),
    SettingsSearchResult(.themeGallery, "More Themes"),
    SettingsSearchResult(.behavior, "Open web links in the default browser"),
    SettingsSearchResult(.behavior, "Open Youtube Videos Externally"),
    SettingsSearchResult(.behavior, "Haptic feedback"),
    SettingsSearchResult(.behavior, "Live Text Analyzer"),
    SettingsSearchResult(.behavior, "Default Launch Feed"),
    SettingsSearchResult(.behavior, "Restore reading session"),
    SettingsSearchResult(.behavior, "Inbox notifications"),
    SettingsSearchResult(.behavior, "Show subscriptions in Spotlight"),
    SettingsSearchResult(.behavior, "Loading limit"),
    SettingsSearchResult(.behavior, "Navigation everywhere"),
    SettingsSearchResult(.behavior, "Loop videos"),
    SettingsSearchResult(.behavior, "Autoplay videos (muted)"),
    SettingsSearchResult(.behavior, "Default mute fullscreen videos"),
    SettingsSearchResult(.behavior, "Pause background audio on fullscreen"),
    SettingsSearchResult(.behavior, "Read on preview media"),
    SettingsSearchResult(.behavior, "Read on scroll"),
    SettingsSearchResult(.behavior, "Hide read posts"),
    SettingsSearchResult(.behavior, "Blur NSFW in opened posts"),
    SettingsSearchResult(.behavior, "Floating post actions"),
    SettingsSearchResult(.behavior, "Blur NSFW"),
    SettingsSearchResult(.behavior, "Save sort per subreddit"),
    SettingsSearchResult(.behavior, "Open media from feed"),
    SettingsSearchResult(.behavior, "Default post sorting"),
    SettingsSearchResult(.behavior, "Default search sorting"),
    SettingsSearchResult(.behavior, "Max Posts Image Height"),
    SettingsSearchResult(.behavior, "Comments Sorting"),
    SettingsSearchResult(.behavior, "Collapse AutoModerator comments"),
    SettingsSearchResult(.behavior, "Comment skipper button"),
    SettingsSearchResult(.behavior, "Jump button mode"),
    SettingsSearchResult(.behavior, "Save comment sort per post"),
    SettingsSearchResult(.general, "Sync credentials"),
    SettingsSearchResult(.general, "Export Settings"),
    SettingsSearchResult(.general, "Import Settings"),
    SettingsSearchResult(.general, "Export Redacted Diagnostics"),
    SettingsSearchResult(.general, "Reset preferences"),
    SettingsSearchResult(.general, "Clear Cache"),
    SettingsSearchResult(.general, "Clear read history"),
    SettingsSearchResult(.general, "Local Favorites"),
    SettingsSearchResult(.appearance, "Dark Background"),
    SettingsSearchResult(.appearance, "Text Size"),
  ]

  static func matching(_ query: String, supportsCredentialSync: Bool = true, supportsLiveText: Bool = true) -> [Self] {
    let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
    return all.filter { item in
      if item.id == "Sync credentials", !supportsCredentialSync { return false }
      if item.id == "Live Text Analyzer", !supportsLiveText { return false }
      return terms.allSatisfy { item.title.localizedStandardContains($0) || item.id.localizedStandardContains($0) }
    }
  }
}
