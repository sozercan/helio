import SwiftUI

struct FeedSwitcherMenu: View {
  @Environment(\.nav) private var nav
  let currentID: String

  private struct Feed {
    let id: String
    let title: LocalizedStringKey
    let icon: String
  }

  private static let feeds = [
    Feed(id: "home", title: "Home", icon: "house"),
    Feed(id: "popular", title: "Popular", icon: "flame"),
    Feed(id: "all", title: "All", icon: "globe.americas"),
    Feed(id: savedKeyword, title: "Saved", icon: "bookmark"),
  ]

  static func shows(for subreddit: Subreddit?) -> Bool {
    #if targetEnvironment(macCatalyst)
      false
    #else
      subreddit.map { builtInFeedIDs.contains($0.id) } ?? false
    #endif
  }

  var body: some View {
    Menu {
      Picker("Feed", selection: Binding(get: { currentID }, set: { id in
        guard id != currentID else { return }
        nav.selectFeed(.reddit(.subFeed(Subreddit(id: id))), popToFeed: true)
      })) {
        ForEach(Self.feeds, id: \.id) { feed in
          Label(feed.title, systemImage: feed.icon).tag(feed.id)
        }
      }
      .pickerStyle(.inline)
    } label: {
      Label("Switch Feed", systemImage: Self.feeds.first { $0.id == currentID }?.icon ?? "house")
    }
    .accessibilityLabel("Switch Feed")
  }
}
