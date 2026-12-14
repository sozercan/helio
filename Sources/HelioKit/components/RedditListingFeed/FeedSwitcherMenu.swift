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
    Feed(id: forYouKeyword, title: "For You", icon: "sparkles"),
    Feed(id: "popular", title: "Popular", icon: "flame"),
    Feed(id: "all", title: "All", icon: "globe.americas"),
    Feed(id: savedKeyword, title: "Saved", icon: "bookmark"),
    Feed(id: discoverKeyword, title: "Discover", icon: "binoculars"),
  ]

  static func feedID(for subreddit: Subreddit?) -> String? {
    #if targetEnvironment(macCatalyst)
      nil
    #else
      subreddit.flatMap { builtInFeedIDs.contains($0.id) ? $0.id : nil }
    #endif
  }

  var body: some View {
    Picker("Feed", selection: Binding(get: { currentID }, set: { id in
      guard id != currentID else { return }
      nav.selectFeed(.reddit(.subFeed(Subreddit(id: id))), popToFeed: true)
    })) {
      let showsForYou = RedditAPI.supportsForYou(RedditCredentialsManager.shared.selectedCredential)
      ForEach(Self.feeds.filter { showsForYou || $0.id != forYouKeyword }, id: \.id) { feed in
        Label(feed.title, systemImage: feed.icon).tag(feed.id)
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
    }
    .accessibilityElement(children: .combine)
    .accessibilityHint("Switch feed")
  }
}

struct FeedTitleRow: View {
  let title: String
  let currentID: String
  @Binding var isVisible: Bool

  var body: some View {
    Menu {
      FeedSwitcherMenu(currentID: currentID)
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
  func feedTitleBar(title: String, feedID: String?, rowVisible: Bool, inBar: Bool) -> some View {
    if let feedID {
      navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .principal) {
            let shown = inBar || !rowVisible
            Menu {
              FeedSwitcherMenu(currentID: feedID)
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
