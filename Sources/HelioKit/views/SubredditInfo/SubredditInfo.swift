import AlertToast
import SwiftDate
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

  @State private var addedToFavs = false
  private let userCollections = UserCollectionsStore.shared
  @Environment(\.useTheme) private var theme
  @Environment(\.screenAccount) private var account
  var body: some View {
    let isliked = userCollections.isLocallyFavorited(subreddit)
    List {
      Group {
        if let data = subreddit.data {
          VStack(spacing: 12) {
            SubredditIcon(subredditIconKit: data.subredditIconKit, size: 125)

            VStack {
              Text("r/\(data.display_name ?? "")")
                .fontSize(22, .bold)
              Text("Created \(data.created == nil ? "at some point" : Date(timeIntervalSince1970: TimeInterval(data.created!)).toFormat("MMM dd, yyyy"))")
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
              Button {
                Task {
                  if !data.user_has_favorited! {
                    let liked = subreddit.localFavoriteToggle()
                    if liked {
                      addedToFavs.toggle()
                    }
                  } else {
                    subreddit.favoriteToggle(account: account?.credential)
                  }
                }
              } label: {
                Label("Favorites", systemImage: (isliked || data.user_has_favorited!) ? "star.fill" : "star")
                  .foregroundColor(.blue)
                  .labelStyle(.iconOnly)
              }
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
        }
      }
      .listRowSeparator(.hidden)
    }
    .themedListBG(theme.lists.bg)
    .navigationBarTitleDisplayMode(.inline)
  }
}
