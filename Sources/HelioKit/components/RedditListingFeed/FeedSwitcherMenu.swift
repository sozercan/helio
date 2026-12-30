import SwiftUI

struct FeedSwitcherMenu: View {
  @Environment(\.nav) private var nav
  let current: Feed

  private struct Choice {
    let feed: Feed
    let title: LocalizedStringKey
    let icon: String
  }

  private static let choices = [
    Choice(feed: .home, title: "Home", icon: "house"),
    Choice(feed: .forYou, title: "For You", icon: "sparkles"),
    Choice(feed: .popular, title: "Popular", icon: "flame"),
    Choice(feed: .all, title: "All", icon: "globe.americas"),
    Choice(feed: .saved, title: "Saved", icon: "bookmark"),
    Choice(feed: .discover, title: "Discover", icon: "binoculars"),
  ]

  static func feed(for subreddit: Subreddit?) -> Feed? {
    #if targetEnvironment(macCatalyst)
      nil
    #else
      subreddit.flatMap { $0.feed.isBuiltIn ? $0.feed : nil }
    #endif
  }

  var body: some View {
    Picker("Feed", selection: Binding(get: { current }, set: { feed in
      guard feed != current else { return }
      nav.selectFeed(.feed(Subreddit(feed)), popToFeed: true)
    })) {
      let showsForYou = RedditAPI.supportsForYou(RedditCredentialsManager.shared.selectedCredential)
      ForEach(Self.choices.filter { showsForYou || $0.feed != .forYou }, id: \.feed) { choice in
        Label(choice.title, systemImage: choice.icon).tag(choice.feed)
      }
    }
    .pickerStyle(.inline)
  }
}

struct FeedTitleMenuLabel: View {
  let title: String
  var large = false

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: large ? 6 : 4) {
      Text(title)
        .font(large ? .largeTitle.bold() : .headline)
        .foregroundStyle(Color.primary)
        .lineLimit(1)
      Image(systemName: "chevron.down")
        .font(large ? .title3.weight(.semibold) : .footnote.weight(.semibold))
        .foregroundStyle(Color.accentColor)
        .accessibilityHidden(true)
    }
    .accessibilityElement(children: .combine)
    .accessibilityHint("Switch feed")
  }
}

struct FeedTitleRow: View {
  let title: String
  let current: Feed
  @Binding var isVisible: Bool

  var body: some View {
    Menu {
      FeedSwitcherMenu(current: current)
    } label: {
      FeedTitleMenuLabel(title: title, large: true)
    }
    .buttonStyle(.plain)
    .frame(maxWidth: .infinity, alignment: .leading)
    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 8, trailing: 16))
    .listRowSeparator(.hidden)
    .listRowBackground(Color.clear)
    .onAppear { isVisible = true }
    .onDisappear { isVisible = false }
  }
}

extension View {
  @ViewBuilder
  func feedTitleBar(title: String, feed: Feed?, rowVisible: Bool, inBar: Bool) -> some View {
    if let feed {
      navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .principal) {
            let shown = inBar || !rowVisible
            Menu {
              FeedSwitcherMenu(current: feed)
            } label: {
              FeedTitleMenuLabel(title: title, large: inBar)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: inBar ? .infinity : nil, alignment: .leading)
            .opacity(shown ? 1 : 0)
            .allowsHitTesting(shown)
            .accessibilityHidden(!shown)
            .animation(.easeInOut(duration: 0.2), value: shown)
          }
        }
    } else {
      self
    }
  }
}
