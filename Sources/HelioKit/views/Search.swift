import Defaults
import NukeUI
import SwiftUI

enum SearchType: String, Codable, CaseIterable {
  case subreddit = "Subreddit"
  case user = "User"
  case post = "Post"
}

struct Search: View {
  @Environment(\.nav) private var nav
  @Environment(\.commandTargets) private var commandTargets
  @State var router: Router
  @State private var searchType: SearchType = .subreddit
  @State private var resultsSubs: [Subreddit] = []
  @State private var resultsUsers: [User] = []
  @State private var resultPosts: [Post] = []
  @State private var loading = false
  @State private var hideSpinner = false
  @State var searchQuery = Debouncer("", delay: 0.25)

  @State private var dummyAllSub: Subreddit? = nil
  @State private var searchViewLoaded: Bool = false
  @State private var searchPresented = false
  @FocusState private var searchFocused: Bool

  @Default(.PostLinkDefSettings) private var postLinkDefSettings
  @Default(.SubredditFeedDefSettings) private var feedDefSettings
  @Default(.searchHistory) private var searchHistory
  @Environment(\.useTheme) private var theme
  @Environment(\.contentWidth) private var contentWidth
  @Environment(\.windowMetrics) private var windowMetrics

  private static func postLinkSettings(_ base: PostLinkDefSettings, blurNSFW: Bool) -> PostLinkDefSettings {
    var copy = base
    copy.blurNSFW = blurNSFW
    return copy
  }

  init(router: Router) {
    self._router = .init(initialValue: router)
  }

  func fetch() {
    if searchQuery.value == "" {
      return
    }
    withAnimation {
      loading = true
    }
    switch searchType {
    case .subreddit:
      resultsSubs.removeAll()
      Task(priority: .userInitiated) {
        let subs = await RedditAPI.shared.searchSubreddits(searchQuery.value)?.map { Subreddit(data: $0) }
        await MainActor.run {
          withAnimation {
            resultsSubs = subs ?? []
            loading = false

            hideSpinner = resultsSubs.isEmpty
          }
        }
      }
    case .user:
      resultsUsers.removeAll()
      Task(priority: .userInitiated) {
        let users = await RedditAPI.shared.searchUsers(searchQuery.value)?.map { User(data: $0) }
        await MainActor.run {
          withAnimation {
            resultsUsers = users ?? []
            loading = false

            hideSpinner = resultsUsers.isEmpty
          }
        }
      }
    case .post:
      resultPosts.removeAll()
      Task(priority: .userInitiated) {
        let newPosts = await dummyAllSub?.fetchPosts(searchText: searchQuery.value, contentWidth: contentWidth)?.0 ?? []
        let actualNewPosts = newPosts.compactMap {
          if case let .post(post) = $0 {
            return post
          }
          return nil
        }
        await MainActor.run {
          withAnimation {
            resultPosts = actualNewPosts
            loading = false

            hideSpinner = resultPosts.isEmpty
          }
        }
      }
    }
  }

  func rememberSearch() {
    searchHistory = SearchHistory.record(searchQuery.value, type: searchType, in: searchHistory)
  }

  func search(_ item: SearchHistoryItem) {
    let unchanged = searchType == item.type && searchQuery.debounced == item.query
    searchType = item.type
    searchQuery.setNow(item.query)
    rememberSearch()
    if unchanged {
      fetch()
    }
    UIApplication.shared.dismissKeyboard()
  }

  func historyRow(_ item: SearchHistoryItem) -> some View {
    HStack(spacing: 12) {
      Image(systemName: item.type.historyIcon)
        .foregroundStyle(.secondary)
        .frame(width: 24)
      Text(item.query)
        .lineLimit(1)
      Spacer()
      Button {
        if let i = searchHistory.firstIndex(of: item) {
          searchHistory[i].isFavorite.toggle()
        }
      } label: {
        Image(systemName: item.isFavorite ? "star.fill" : "star")
          .foregroundStyle(item.isFavorite ? Color.yellow : Color.secondary)
      }
      .buttonStyle(.plain)
    }
    .contentShape(Rectangle())
    .onTapGesture { search(item) }
    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
      Button(role: .destructive) {
        withAnimation { searchHistory.removeAll { $0.id == item.id } }
      } label: {
        Label("Delete", systemImage: "trash")
      }
    }
  }

  private func presentSearchField() {
    searchPresented = true
    searchFocused = true
  }

  var body: some View {
    NavigationStack(path: $router.fullPath) {
      List {
        Group {
          Section {
            Picker("Search for", selection: $searchType.animation(.interactiveSpring())) {
              ForEach(SearchType.allCases, id: \.self) { type in
                Text(type.rawValue).tag(type)
              }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .id("options")
          }

          if searchQuery.value.isEmpty {
            let favorites = searchHistory.filter(\.isFavorite)
            let recents = searchHistory.filter { !$0.isFavorite }
            if !favorites.isEmpty {
              Section("Favorite searches") {
                ForEach(favorites) { historyRow($0) }
              }
            }
            if !recents.isEmpty {
              Section {
                ForEach(recents) { historyRow($0) }
              } header: {
                HStack {
                  Text("Recent searches")
                  Spacer()
                  Button("Clear") {
                    withAnimation { searchHistory.removeAll { !$0.isFavorite } }
                  }
                  .font(.subheadline)
                }
              }
            }
          } else {
            let suggestions = SearchHistory.suggestions(for: searchQuery.value, in: searchHistory)
            if !suggestions.isEmpty {
              Section {
                ForEach(suggestions) { historyRow($0) }
              }
            }
          }

          Section {
            switch searchType {
            case .subreddit:
              ForEach(resultsSubs) { sub in
                SubredditLink(sub: sub)
                  .simultaneousGesture(TapGesture().onEnded { rememberSearch() })
                  .listRowInsets(EdgeInsets())
              }
            case .user:
              ForEach(resultsUsers) { user in
                UserLink(user: user)
                  .simultaneousGesture(TapGesture().onEnded { rememberSearch() })
                  .listRowInsets(EdgeInsets())
              }
            case .post:
              if let dummyAllSub {
                let feedSnapshot = feedDefSettings
                let postLinkSnapshot = postLinkDefSettings
                ForEach(resultPosts) { post in
                  if let helioData = post.helioData {
                    let postKeys = SubredditFeedDefSettings.postSubredditLookupKeys(
                      subredditID: post.data?.subreddit_id,
                      subredditName: post.data?.subreddit,
                    )
                    let effectiveBlur = feedSnapshot.effectiveBlurNSFW(
                      for: postKeys,
                      globalDefault: postLinkSnapshot.blurNSFW,
                    )
                    let rowSettings = Self.postLinkSettings(postLinkSnapshot, blurNSFW: effectiveBlur)
                    PostLink(id: post.id, theme: theme.postLinks, showSub: true, compactPerSubreddit: nil, contentWidth: contentWidth, defSettings: rowSettings)
                      .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                      .simultaneousGesture(TapGesture().onEnded { rememberSearch() })
                      .animation(.default, value: resultPosts)
                      .environment(\.contextPost, post)
                      .environment(\.contextSubreddit, dummyAllSub)
                      .environment(\.contextPostHelioData, helioData)
                  }
                }
              }
            }
          }
        }
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
      }
      .themedListBG(theme.lists.bg)
      .listStyle(.plain)
      .loader(loading, hideSpinner && !searchQuery.value.isEmpty)
      .attachViewControllerToRouter(tabID: .search)
      .injectInTabDestinations()
      .scrollDismissesKeyboard(.automatic)
      .searchable(text: $searchQuery.value, isPresented: $searchPresented, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Reddit")
      .searchFocused($searchFocused)
      .autocorrectionDisabled(true)
      .textInputAutocapitalization(.none)
      .refreshable { fetch() }
      .onSubmit(of: .search) {
        rememberSearch()
        fetch()
      }
      .navigationTitle("Search")
      .readableWidth()
      .relayoutPosts({ resultPosts }, contentWidth: contentWidth, theme: theme)
      .onChange(of: resultPosts) { _, posts in
        posts.forEach { $0.relayout(contentWidth: contentWidth, theme: theme, windowHeight: windowMetrics.size.height) }
      }
      .onChange(of: [searchType.rawValue, searchQuery.debounced]) {
        if searchQuery.debounced == "" {
          resultsSubs = []
          resultsUsers = []
          resultPosts = []
        }
        fetch()
      }
      .onAppear {
        if !searchViewLoaded {
          dummyAllSub = Subreddit(id: "all")
          searchViewLoaded = true
          presentSearchField()
        }
        if commandTargets.takeSearchFocusRequest() {
          presentSearchField()
        }
      }
      .commandTarget(CommandTargets.Target(kind: .search, refresh: searchQuery.value.isEmpty ? nil : { fetch() }, focusSearch: { presentSearchField() }), updatingWith: searchQuery.value.isEmpty)
      .onChange(of: nav.searchFocusRequest) {
        presentSearchField()
      }
      .onChange(of: nav.activeTab) { _, tab in
        if tab == .search, searchQuery.value.isEmpty, router.fullPath.isEmpty {
          presentSearchField()
        }
      }
    }
  }
}

private extension SearchType {
  var historyIcon: String {
    switch self {
    case .subreddit: "r.square"
    case .user: "person"
    case .post: "doc.text"
    }
  }
}
