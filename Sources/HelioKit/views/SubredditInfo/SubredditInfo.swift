import SwiftUI

enum SubInfoTabs: String, CaseIterable, Identifiable {
  var id: Self {
    self
  }

  case info = "Info"
  case rules = "Rules"
  case wiki = "Wiki"
  case myposts = "My posts"

  var symbol: String {
    switch self {
    case .info: "info.circle"
    case .rules: "list.number"
    case .wiki: "book"
    case .myposts: "doc.text"
    }
  }
}

@MainActor @Observable
final class CommunitySession {
  var selectedTab = SubInfoTabs.info
  var loadFailed = false
}

struct SubredditInfo: View {
  var subreddit: Subreddit
  @Bindable private var session: CommunitySession
  @Environment(\.readingPane) private var pane
  @Environment(\.nav) private var nav
  @Environment(\.navPlace) private var place
  @Environment(\.useTheme) private var theme
  @Environment(\.screenAccount) private var account

  init(subreddit: Subreddit, state: ScreenState) {
    self.subreddit = subreddit
    session = state.keep { CommunitySession() }.model
  }

  private var choices: some View {
    VStack(spacing: 2) {
      ForEach(SubInfoTabs.allCases) { tab in
        let selected = tab == session.selectedTab
        Button {
          nav[place.tab].paneDetails = []
          session.selectedTab = tab
        } label: {
          HStack {
            Label(LocalizedStringKey(tab.rawValue), systemImage: tab.symbol)
            Spacer()
            if selected {
              Image(systemName: "checkmark")
            }
          }
          .padding(.horizontal, 16)
          .frame(minHeight: 44)
          .contentShape(Rectangle())
          .foregroundStyle(selected ? theme.general.accentColor() : theme.postLinks.theme.titleText.color())
          .background(theme.general.accentColor().opacity(selected ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }.padding(.horizontal)
  }

  var body: some View {
    List {
      Group {
        if let data = subreddit.data {
          if pane != .activity {
            VStack(spacing: 12) {
              SubredditIcon(subredditIconKit: data.subredditIconKit, size: pane == .details ? 84 : 125)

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

              if pane == .details {
                CommunityStats(subreddit: subreddit)
                choices
              } else {
                Picker("", selection: $session.selectedTab) {
                  ForEach(SubInfoTabs.allCases) { tab in
                    Text(tab.rawValue)
                  }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: .infinity)
              }
            }
            .id("header")
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            .toolbar {
              ToolbarItem {
                FavoriteButton(subreddit: subreddit)
              }
            }
          }

          if pane != .details {
            switch session.selectedTab {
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
        } else if session.loadFailed {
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
    .navigationTitle(pane == .activity ? LocalizedStringKey(session.selectedTab.rawValue) : "")
    .task {
      if pane != .activity {
        await load()
      }
    }
  }

  private func load() async {
    session.loadFailed = false
    await subreddit.loadIfNeeded(account: account?.credential)
    guard !Task.isCancelled else { return }
    session.loadFailed = subreddit.data == nil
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
