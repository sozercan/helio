import Defaults
import SwiftUI

struct Search: View {
  @Environment(\.nav) private var nav
  @Environment(\.commandTargets) private var commandTargets
  @State var router: Router
  @State private var query = GlobalSearch.Query(sorting: Defaults[.SubredditFeedDefSettings].preferredSearchSort)
  @State private var search = GlobalSearch()
  @State private var searchViewLoaded: Bool = false
  @State private var searchPresented = false
  @FocusState private var searchFocused: Bool

  @Default(.PostLinkDefSettings) private var postLinkDefSettings
  @Default(.SubredditFeedDefSettings) private var feedDefSettings
  @Default(.searchHistory) private var searchHistory
  @Environment(\.useTheme) private var theme
  @Environment(\.contentWidth) private var contentWidth
  @Environment(\.windowMetrics) private var windowMetrics

  init(router: Router) {
    self._router = .init(initialValue: router)
  }

  private func rememberSearch() {
    searchHistory = SearchHistory.record(query.text, type: query.type, in: searchHistory)
  }

  private func repeatSearch(_ item: SearchHistoryItem) {
    query = .init(text: item.query, type: item.type, sorting: query.sorting)
    rememberSearch()
    search.run(query, trigger: .submit)
    UIApplication.shared.dismissKeyboard()
  }

  func historyRow(_ item: SearchHistoryItem) -> some View {
    HStack(spacing: 12) {
      Button {
        repeatSearch(item)
      } label: {
        HStack(spacing: 12) {
          Image(systemName: item.type.historyIcon)
            .foregroundStyle(.secondary)
            .frame(width: 24)
            .accessibilityLabel(item.type.title)
          Text(item.query)
            .lineLimit(1)
          Spacer()
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      Button {
        if let i = searchHistory.firstIndex(of: item) {
          searchHistory[i].isFavorite.toggle()
        }
      } label: {
        Image(systemName: item.isFavorite ? "star.fill" : "star")
          .foregroundStyle(item.isFavorite ? Color.yellow : Color.secondary)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(item.isFavorite ? "Remove from Favorites" : "Add to Favorites")
    }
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

  @ViewBuilder
  private var results: some View {
    let manager = search.manager
    ForEach(manager.entities) { entity in
      resultRow(entity)
        .simultaneousGesture(TapGesture().onEnded { rememberSearch() })
        .listRowInsets(EdgeInsets())
        .onAppear { manager.elementAppeared(entity: entity) }
    }
    switch manager.displayMode {
    case .loading:
      ProgressView().frame(maxWidth: .infinity)
    case .empty:
      Text("No results found").foregroundStyle(.secondary).frame(maxWidth: .infinity)
    case .error:
      VStack(spacing: 10) {
        Text("Couldn't load search results")
        Button("Retry", systemImage: "arrow.clockwise") {
          Task { await manager.retry() }
        }
        .buttonStyle(.actionSecondary)
      }
      .frame(maxWidth: .infinity)
    case .items, .onlyHiddenPosts:
      if manager.isLoadingMore {
        ProgressView().frame(maxWidth: .infinity)
      } else if manager.canLoadMore {
        VStack(spacing: 10) {
          if manager.displayMode == .onlyHiddenPosts {
            Text("Only filtered results so far").foregroundStyle(.secondary)
          }
          Button("Load more", systemImage: "arrow.down") {
            Task { await manager.loadMore() }
          }
          .buttonStyle(.actionSecondary)
        }
        .frame(maxWidth: .infinity)
      }
    case .endOfFeed:
      EmptyView()
    }
  }

  @ViewBuilder
  private func resultRow(_ entity: RedditEntityType) -> some View {
    switch entity {
    case let .subreddit(sub):
      SubredditLink(sub: sub)
    case let .user(user):
      UserLink(user: user)
    case let .post(post):
      if let helioData = post.helioData {
        let veil = feedDefSettings.veil(for: post.data, blurNSFW: postLinkDefSettings.blurNSFW, blurSpoilers: postLinkDefSettings.blurNSFW)
        PostLink(post: post, helioData: helioData, theme: theme.postLinks, showSub: true, compact: helioData.layout == .compact, contentWidth: contentWidth, defSettings: postLinkDefSettings, veil: veil)
      }
    case .multi, .message, .comment:
      EmptyView()
    }
  }

  var body: some View {
    NavigationStack(path: $router.fullPath) {
      List {
        Group {
          Section {
            Picker("Search for", selection: $query.type.animation(.interactiveSpring())) {
              ForEach(SearchType.allCases, id: \.self) { type in
                Text(type.title).tag(type)
              }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .id("options")
            if query.type == .post {
              SearchSortMenu(sorting: $query.sorting)
            }
          }

          if query.trimmed.isEmpty {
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
            let suggestions = SearchHistory.suggestions(for: query.text, in: searchHistory)
            if !suggestions.isEmpty {
              Section {
                ForEach(suggestions) { historyRow($0) }
              }
            }
          }

          if !query.trimmed.isEmpty {
            Section { results }
          }
        }
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
      }
      .themedListBG(theme.lists.bg)
      .listStyle(.plain)
      .modifier(DropsFilteredPosts(manager: search.manager))
      .tracksRowsScrolledPast()
      .attachViewControllerToRouter(tabID: .search)
      .injectInTabDestinations(.tab(.search))
      .scrollDismissesKeyboard(.automatic)
      .searchable(text: $query.text, isPresented: $searchPresented, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Reddit")
      .searchFocused($searchFocused)
      .autocorrectionDisabled(true)
      .textInputAutocapitalization(.none)
      .refreshable { await search.run(query, trigger: .refresh)?.value }
      .onSubmit(of: .search) {
        rememberSearch()
        search.run(query, trigger: .submit)
      }
      .navigationTitle("Search")
      .readableWidth()
      .relayoutPosts({ search.posts }, contentWidth: contentWidth, theme: theme)
      .onChange(of: PostSurface(width: contentWidth, windowHeight: windowMetrics.size.height, displayScale: windowMetrics.displayScale, capsMediaHeight: postLinkDefSettings.maxMediaHeightScreenPercentage.isCap), initial: true) { search.manager.surface = $1 }
      .onChange(of: feedDefSettings.chunkLoadSize, initial: true) { search.manager.chunkSize = feedDefSettings.chunkLoadSize }
      .onChange(of: feedDefSettings.preferredSearchSort) { _, value in query.sorting = value }
      .onChange(of: query) { search.run(query) }
      .onAppear {
        if !searchViewLoaded {
          searchViewLoaded = true
          presentSearchField()
        }
        if commandTargets.takeSearchFocusRequest() {
          presentSearchField()
        }
      }
      .commandTarget(CommandTargets.Target(kind: .search, place: .tab(.search), refresh: query.trimmed.isEmpty ? nil : { search.run(query, trigger: .refresh) }, focusSearch: { presentSearchField() }), updatingWith: query.trimmed.isEmpty)
      .onChange(of: nav.searchFocusRequest) {
        presentSearchField()
      }
      .onChange(of: nav.activeTab) { _, tab in
        if tab == .search, query.trimmed.isEmpty, router.fullPath.isEmpty {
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
