import SwiftUI

enum SubInfoTabs: String, CaseIterable, Identifiable {
  var id: Self {
    self
  }

  case info = "Info"
  case rules = "Rules"
  case wiki = "Wiki"
  case myposts = "My posts"
}

struct SubredditInfo: View {
  var subreddit: Subreddit

  @State private var selectedTab: SubInfoTabs = .info

  @State private var loadFailed = false
  @Environment(\.useTheme) private var theme
  @Environment(\.screenAccount) private var account
  var body: some View {
    List {
      Group {
        if let data = subreddit.data {
          VStack(spacing: 12) {
            SubredditIcon(subredditIconKit: data.subredditIconKit, size: 125)

            VStack {
              Text("r/\(data.display_name ?? "")")
                .fontSize(22, .bold)
              Text("Created \(data.created == nil ? "at some point" : Date(timeIntervalSince1970: TimeInterval(data.created!)).joinedLabel)")
                .fontSize(16, .medium)
                .foregroundStyle(Color.secondaryText)
              HStack {
                SubscribeButton(subreddit: subreddit)
              }
            }

            Picker("", selection: $selectedTab) {
              ForEach(SubInfoTabs.allCases) { tab in
                Text(tab.rawValue)
              }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: .infinity)
          }
          .id("header")
          .listRowBackground(Color.clear)
          .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
          .toolbar {
            ToolbarItem {
              FavoriteButton(subreddit: subreddit)
            }
          }

          switch selectedTab {
          case .info:
            SubredditInfoTab(subreddit: subreddit)
              .listRowBackground(Color.clear)
              .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
          case .myposts:
            SubredditMyPostsTab(subreddit: subreddit)
          case .rules:
            SubredditRulesTab(subreddit: subreddit)
          case .wiki:
            SubredditWikiTab(subreddit: subreddit)
          }
        } else if loadFailed {
          VStack(spacing: 12) {
            Text("There was an error")
              .foregroundStyle(Color.secondaryText)
            Button("Try again", systemImage: "arrow.clockwise") {
              Task { await load() }
            }
            .buttonStyle(.actionSecondary)
          }
          .frame(maxWidth: .infinity, minHeight: 200)
          .listRowBackground(Color.clear)
        } else {
          ProgressView()
            .frame(maxWidth: .infinity, minHeight: 200)
            .listRowBackground(Color.clear)
        }
      }
      .listRowSeparator(.hidden)
    }
    .themedListBG(theme.lists.bg)
    .navigationBarTitleDisplayMode(.inline)
    .task { await load() }
  }

  private func load() async {
    loadFailed = false
    await subreddit.loadIfNeeded(account: account?.credential)
    loadFailed = subreddit.data == nil
  }
}

private struct FavoriteButton: View {
  @FetchRequest private var subs: FetchedResults<CachedSub>
  @Environment(\.screenAccount) private var account
  var subreddit: Subreddit

  init(subreddit: Subreddit) {
    self.subreddit = subreddit
    _subs = CachedSub.rows(fullname: subreddit.data?.name)
  }

  var body: some View {
    let favorite = UserCollectionsStore.shared.isLocallyFavorited(subreddit)
      || subs.membership(fullname: subreddit.data?.name, credentialID: account?.id).favorite
    Button {
      subreddit.favoriteToggle(account: account?.credential)
    } label: {
      Label(favorite ? "Remove from Favorites" : "Add to Favorites", systemImage: favorite ? "star.fill" : "star")
        .foregroundStyle(.blue)
        .labelStyle(.iconOnly)
    }
  }
}
