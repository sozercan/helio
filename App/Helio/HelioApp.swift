import AppIntents
import HelioKit
import SwiftUI

@main
struct HelioApp: App {
  @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

  var body: some Scene {
    HelioScene()
  }
}

struct HelioAppIntentsPackage: AppIntentsPackage {
  static var includedPackages: [any AppIntentsPackage.Type] {
    [HelioKitIntentsPackage.self]
  }
}

struct HelioShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(intent: OpenInboxIntent(), phrases: ["Open my inbox in \(.applicationName)", "Check \(.applicationName) inbox"], shortTitle: "Inbox", systemImageName: "tray")
    AppShortcut(intent: SearchRedditIntent(), phrases: ["Search Reddit in \(.applicationName)", "Search \(.applicationName)"], shortTitle: "Search", systemImageName: "magnifyingglass")
    AppShortcut(intent: OpenSubredditIntent(), phrases: ["Open a subreddit in \(.applicationName)"], shortTitle: "Open Subreddit", systemImageName: "text.bubble")
  }
}
