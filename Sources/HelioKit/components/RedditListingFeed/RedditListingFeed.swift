import Defaults
import Nuke
import SwiftUI

struct RedditListingFeed<Header: View, Footer: View>: View {
  @Environment(\.nav) private var nav
  private var showSubInPosts: Bool
  private var title: String
  private var theme: ThemeBG
  private var header: () -> Header
  private var footer: () -> Footer
  private var subreddit: Subreddit?
  private var sessionFeedName: String?
  private var disableSearch: Bool
  private var extraActions: [ScreenAction]
  private var onRefresh: (() async -> Void)?
  private let moderationApplies: @MainActor () -> Bool
  private let hidesUnhidden: @MainActor () -> Bool
  private let fetch: FeedItemsManager.ItemsFetchFn
  private let source: AnyHashable?
  private let refresher: FeedRefresher?
  private let nothingSentText: String?
  @Environment(\.screenAccount) private var account

  init(showSubInPosts: Bool = false, title: String, theme: ThemeBG, fetch: @escaping FeedItemsManager.ItemsFetchFn, @ViewBuilder header: @escaping () -> Header = { EmptyView() }, @ViewBuilder footer: @escaping () -> Footer = { EmptyView() }, initialSorting: SubListingSortOption? = nil, disableSearch: Bool = true, subreddit: Subreddit? = nil, sessionFeedName: String? = nil, source: AnyHashable? = nil, refresher: FeedRefresher? = nil, hideReadPosts: Bool = false, hideFilteredSubreddits: Bool = false, hideFilteredContent: Bool = false, moderationApplies: @escaping @MainActor () -> Bool = { true }, hidesUnhidden: @escaping @MainActor () -> Bool = { false }, extraActions: [ScreenAction] = [], state: ScreenState = ScreenState(), nothingSentText: String? = nil, onRefresh: (() async -> Void)? = nil) {
    self.extraActions = extraActions
    self.onRefresh = onRefresh
    self.moderationApplies = moderationApplies
    self.hidesUnhidden = hidesUnhidden
    self.showSubInPosts = showSubInPosts
    self.title = title
    self.theme = theme
    self.header = header
    self.footer = footer
    self.subreddit = subreddit
    self.sessionFeedName = sessionFeedName ?? subreddit.flatMap { ReadingSessionStore.feedIdentifier(for: .feed($0)) }
    self.disableSearch = disableSearch
    self.source = source
    self.refresher = refresher
    self.nothingSentText = nothingSentText
    self.fetch = fetch
    let includesHiddenPosts: @MainActor () -> Bool = { [subreddit] in
      guard let subreddit,
            subreddit.feed.community != nil,
            let credential = RedditCredentialsManager.shared.selectedCredential,
            !credential.isWebSession
      else { return false }
      return CachedDefaults[.SubredditFeedDefSettings].showHiddenPerSubreddit[subreddit.feed] ?? false
    }
    let returnsBeforeEarlyPage: @MainActor (SubListingSortOption?, Int, RedditCredential) -> Int? = { [subreddit] sorting, limit, credential in
      guard let subreddit else { return nil }
      return FeedPrefetch.shared.returnsBefore(.init(account: credential.authorizationID, feed: subreddit.feed, sort: sorting ?? .best, limit: limit))
    }
    let make = { FeedItemsManager(sorting: initialSorting, hideReadPosts: hideReadPosts, hideFilteredSubreddits: hideFilteredSubreddits, hideFilteredContent: hideFilteredContent, moderationApplies: moderationApplies, hidesUnhidden: hidesUnhidden, includesHiddenPosts: includesHiddenPosts, returnsBeforeEarlyPage: returnsBeforeEarlyPage, fetchFn: fetch) }
    self._kept = .init(initialValue: state.keep(make))
    self._filters = FetchRequest<CachedFilter>(sortDescriptors: [NSSortDescriptor(key: "text", ascending: true)], predicate: CachedFilter.predicate(for: subreddit?.feed.community), animation: .default)
  }

  private static var emptyText: String {
    String(localized: "Nothing around here :(")
  }

  @FetchRequest private var filters: FetchedResults<CachedFilter>

  @SilentState private var fetchedFilters: Bool = false

  @State private var kept: KeptModel<FeedItemsManager>
  private var itemsManager: FeedItemsManager {
    kept.model
  }

  @State private var searchPresented = false
  @State private var titleRowVisible = true
  @FocusState private var searchFocused: Bool
  @State private var feedMinX: CGFloat = 0
  @State private var restoredPersistedAnchor = false
  @State private var restoreAnchorGeneration: UInt64 = 0

  @Environment(\.useTheme) private var selectedTheme
  @Environment(\.contentWidth) private var contentWidth
  @Environment(\.displayScale) private var displayScale
  @Environment(\.navPlace) private var navPlace
  @Environment(\.windowMetrics) private var windowMetrics
  @Environment(\.paneHingeEdges) private var paneHingeEdges
  @Environment(\.duoExpand) private var expand
  @Environment(\.duoSource) private var duoSource

  @Default(.PostLinkDefSettings) private var postLinkDefSettings
  @Default(.SubredditFeedDefSettings) private var feedDefSettings

  func refetch(clearItems: Bool = false) async {
    restoreAnchorGeneration &+= 1
    async let extra: Void = onRefresh?() ?? ()
    await itemsManager.reload(clearItems: clearItems)
    await fetchFiltersIfNeeded()
    await extra
  }

  private func fetchFiltersIfNeeded() async {
    guard let subreddit, !fetchedFilters else { return }
    fetchedFilters = true
    await subreddit.fetchAndCacheFlairs(account: account?.credential)
  }

  private var supportsShowHiddenForCurrentAccount: Bool {
    guard subreddit?.feed.community != nil, let credential = account?.credential else { return false }
    return !credential.isWebSession
  }

  private var supportsPerSubredditPreferences: Bool {
    subreddit?.feed.community != nil
  }

  private func offersFeedOptions(_ subreddit: Subreddit, filters: [ShallowCachedFilter]) -> Bool {
    !PostLayout.available(for: subreddit.feed).isEmpty || !filters.isEmpty || itemsManager.selectedFilter != nil
      || supportsPerSubredditPreferences || supportsShowHiddenForCurrentAccount
  }

  private struct ReloadKey: Equatable {
    let authorization: RedditCredential.AuthorizationID?
    let showHidden: Bool
    let source: AnyHashable?
  }

  private var reloadKey: ReloadKey {
    ReloadKey(authorization: account?.authorization, showHidden: effectiveShowHidden, source: source)
  }

  private var effectiveShowHidden: Bool {
    guard supportsShowHiddenForCurrentAccount, let subreddit else { return false }
    return feedDefSettings.showHiddenPerSubreddit[subreddit.feed] ?? false
  }

  private func veil(for post: Post, feedSnapshot: SubredditFeedDefSettings, settings: PostLinkDefSettings) -> Sensitivity? {
    feedSnapshot.veil(for: post.data, listedIn: subreddit?.feed, blurNSFW: settings.blurNSFW, blurSpoilers: settings.blurNSFW)
  }

  private func feedErrorSection(_ failure: RequestFailure) -> some View {
    Section {
      RequestFailureView(failure: failure, text: "There was an error", retryTitle: "Manually reload") {
        Task { await itemsManager.retry() }
      }
      .frame(maxWidth: .infinity)
      .id("error-load-more-manual")
    }
  }

  var body: some View {
    let shallowCachedFilters = filters.map { $0.getShallow() }
    let feedSnapshot = feedDefSettings
    let postLinkSettings = postLinkDefSettings
    let isThereDivider = selectedTheme.postLinks.divider.style != .no
    let paddingH = selectedTheme.postLinks.theme.outerHPadding
    let paddingV = selectedTheme.postLinks.spacing / (isThereDivider ? 4 : 2)
    let compactByDefault = postLinkSettings.compactMode.enabled
    let posture = windowMetrics.duoPosture
    let canvas = subreddit.map { feedSnapshot.layout(for: .feed($0.feed), compactByDefault: compactByDefault, posture: posture) } == .canvas
    let switcherFeed = FeedSwitcherMenu.feed(for: subreddit)
    let switcherInBar = switcherFeed != nil && windowMetrics.usesVerticalBar && paneHingeEdges.isEmpty
    let switcherRow = switcherFeed != nil && !switcherInBar
    ScrollViewReader { proxy in
      List {
        if switcherRow, let switcherFeed {
          FeedTitleRow(title: title, current: switcherFeed, isVisible: $titleRowVisible)
        }
        if !disableSearch {
          PaneSearchRow(text: Bindable(itemsManager).searchQuery.value, isPresented: $searchPresented, focused: $searchFocused, inList: switcherRow)
        }
        header()

        Group {
          switch itemsManager.displayMode {
          case .loading:
            Section {
              ProgressView()
                .frame(maxWidth: .infinity, minHeight: 300)
                .padding(.bottom, 32)
                .id("initial-loading-indicator")
            }
          case .empty:
            Text(itemsManager.redditSentNothing ? nothingSentText ?? Self.emptyText : Self.emptyText)
              .multilineTextAlignment(.center)
              .frame(maxWidth: .infinity)
          case .error, .endOfFeed, .items, .onlyHiddenPosts:
            if canvas {
              Section {
                canvasRows(grid: canvasGrid(minX: feedMinX), feedSnapshot: feedSnapshot, settings: postLinkSettings)
              }
            }
            Section {
              ForEach(canvas ? [] : itemsManager.entities) { el in
                let lifecycle = FeedRowLifecycle(manager: itemsManager, entity: el)
                VStack(alignment: .leading, spacing: 0) {
                  switch el {
                  case let .post(post):
                    if let helioData = post.helioData {
                      let compact = feedSnapshot.layout(for: helioData.layoutScope, compactByDefault: compactByDefault, posture: posture) == .compact
                      PostLink(post: post, helioData: helioData, theme: selectedTheme.postLinks, showSub: showSubInPosts, compact: compact, contentWidth: contentWidth, defSettings: postLinkSettings, veil: veil(for: post, feedSnapshot: feedSnapshot, settings: postLinkSettings))
                        .modifier(lifecycle)
                        .padding(EdgeInsets(top: paddingV, leading: paddingH, bottom: paddingV, trailing: paddingH))

                      if isThereDivider {
                        Group {
                          if compact, paddingH == 0 {
                            selectedTheme.lists.dividersColors()
                              .frame(height: 1 / displayScale)
                              .padding(.leading, selectedTheme.postLinks.theme.innerPadding.horizontal)
                              .background(selectedTheme.postLinks.theme.bg.color())
                          } else {
                            NiceDivider(divider: selectedTheme.postLinks.divider)
                          }
                        }
                        .frame(minHeight: 1)
                      }
                    }
                  case let .subreddit(sub):
                    SubredditLink(sub: sub)
                      .modifier(lifecycle)
                  case .multi: EmptyView()
                  case let .comment(comment):
                    VStack(spacing: 8) {
                      ShortCommentPostLink(comment: comment)
                        .padding(.horizontal, 12)
                      if let commentHelioData = comment.helioData {
                        CommentLink(comment: comment, commentHelioData: commentHelioData)
                      }
                    }
                    .padding(.vertical, 12)
                    .background(PostLinkBG(theme: selectedTheme.postLinks.theme, stickied: false, secondary: false))
                    .mask(RR(selectedTheme.postLinks.theme.cornerRadius, Color.black))
                    .allowsHitTesting(false)
                    .contentShape(Rectangle())
                    .contextMenu {
                      if comment.data?.can_mod_post == true {
                        ModerationMenuItems(target: .comment(comment))
                      }
                    }
                    .onTapGesture {
                      if let data = comment.data, let postID = data.link_id.flatMap({ ThingID(fullname: $0) }) {
                        nav.to(.post(Post(id: postID.bareID, subreddit: data.subreddit), comment: comment.identity), from: navPlace)
                      }
                    }
                    .onScrolledPast {}
                    .modifier(lifecycle)
                    .padding(EdgeInsets(top: paddingV, leading: paddingH, bottom: paddingV, trailing: paddingH))
                  case let .user(user):
                    UserLink(user: user)
                      .modifier(lifecycle)
                  case let .message(message):
                    MessageLink(message: message)
                      .modifier(lifecycle)
                  }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .listRowInsets(EdgeInsets())
              }
            }

            if itemsManager.displayMode == .endOfFeed {
              Section {
                EndOfFeedView()
              }
            }

            if itemsManager.displayMode == .onlyHiddenPosts {
              Section {
                VStack {
                  Text("Only posts you've read or filtered out so far")

                  Button("Load more", systemImage: "arrow.down") {
                    Task { await itemsManager.loadMore() }
                  }
                  .buttonStyle(.actionSecondary)
                }
                .frame(maxWidth: .infinity)
                .compositingGroup()
                .opacity(0.5)
                .id("only-read-load-more")
              }
            }

            if case let .error(_, failure) = itemsManager.displayMode {
              feedErrorSection(failure)
            }
          }

          if itemsManager.isLoadingMore {
            Section {
              ProgressView()
                .frame(maxWidth: .infinity, minHeight: 150)
                .id("loading-more-indicator")
            }
          }
        }
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)

        footer()
      }
      .themedListBG(theme)
      .if(!disableSearch) { $0.paneSearchable(text: Bindable(itemsManager).searchQuery.value, isPresented: $searchPresented, focused: $searchFocused, placement: .navigationBarDrawer(displayMode: .automatic), inList: switcherRow) }
      .touchScrollIndicators(.never)
      .listStyle(.plain)
      .navigationTitle(title)
      .smallTitleOnMac()
      .feedTitleBar(title: title, feed: switcherFeed, rowVisible: titleRowVisible, inBar: switcherInBar)
      .environment(\.defaultMinListRowHeight, 1)
      .environment(\.feedPostsSource, itemsManager)
      .environment(\.screenAccount, itemsManager.account ?? account)
      .toolbar {
        if let expand, navPlace == .posts(.feed) {
          ToolbarItem(placement: .topBarTrailing) {
            Button(duoSource == nil ? "Restore Panes" : "Expand Feed", systemImage: duoSource == nil ? "rectangle.split.2x1" : "arrow.up.left.and.arrow.down.right") { expand.wrappedValue = duoSource == nil ? nil : .feed }
          }
        }
        if ScreenAction.showsInNavigationBar {
          ForEach(extraActions) { action in
            ToolbarItem(placement: .topBarTrailing) {
              ScreenActionToolbarButton(action: action)
            }
          }
        }
        if ScreenAction.showsInNavigationBar {
          if itemsManager.query.search != nil {
            ToolbarItem(placement: .topBarTrailing) {
              SearchSortMenu(sorting: Bindable(itemsManager).searchSort, inToolbar: true)
            }
          } else if let sorting = sortSelection {
            ToolbarItem(placement: .topBarTrailing) {
              FeedSortMenu(sorting: sorting)
            }
          }
        }
        if ScreenAction.showsInNavigationBar, let subreddit, offersFeedOptions(subreddit, filters: shallowCachedFilters) {
          ToolbarItem(placement: .topBarTrailing) {
            FeedOptionsMenu(
              subreddit: subreddit,
              canConfigurePerSubreddit: supportsPerSubredditPreferences,
              canShowHidden: supportsShowHiddenForCurrentAccount,
              filters: shallowCachedFilters,
              selectedFilter: Bindable(itemsManager).selectedFilter,
            )
          }
        }
        if ScreenAction.showsInNavigationBar, let sub = subreddit, let community = sub.feed.community {
          SubredditInfoToolbarItem(subreddit: sub, community: community, place: navPlace)
        }
      }
      .relayoutPosts({ itemsManager.feedPosts }, contentWidth: contentWidth, theme: selectedTheme)
      .refreshable { await refetch() }
      .commandTarget(CommandTargets.Target(
        kind: .feed,
        place: navPlace,
        refresh: { Task { await refetch() } },
        focusSearch: disableSearch ? nil : {
          searchPresented = true
          searchFocused = true
        },
        posts: { itemsManager.feedPosts },
        reveal: { itemsManager.reveal($0.id) },
        canLoadMore: { itemsManager.canLoadMore },
        loadMore: { await itemsManager.loadMore() },
        actions: actions(filters: shallowCachedFilters, compactByDefault: compactByDefault),
      ))
      .onChange(of: reloadKey) { oldValue, newValue in
        if oldValue.authorization != newValue.authorization {
          restoreAnchorGeneration &+= 1
          restoredPersistedAnchor = false
        }
        if oldValue.source != newValue.source {
          itemsManager.changeSource(to: fetch, moderationApplies: moderationApplies, hidesUnhidden: hidesUnhidden)
        }
        Task { await refetch(clearItems: true) }
      }
      .onChange(of: feedDefSettings.chunkLoadSize) { itemsManager.chunkSize = $1 }
      .modifier(DropsFilteredPosts(manager: itemsManager))
      .retriesWhenConnectionReturns(if: { itemsManager.canRetryByItself }, retry: { await itemsManager.retryByItself() })
      .tracksRowsScrolledPast()
      .onScrollPhaseChange { oldPhase, phase in
        if phase == .interacting || phase == .decelerating {
          restoreAnchorGeneration &+= 1
        }
        if phase == .idle, oldPhase != .idle {
          itemsManager.saveScrollAnchor()
          if Defaults[.BehaviorDefSettings].restoreReadingSession,
             let feedName = sessionFeedName
          {
            nav.saveScrollAnchor(itemsManager.scrollAnchorID, in: feedName)
          }
        }
      }
      .onAppear {
        refresher?.manager = itemsManager
        if kept.takesOverOnAppear() {
          itemsManager.replaceFetch(fetch, moderationApplies: moderationApplies, hidesUnhidden: hidesUnhidden)
          if let anchor = itemsManager.scrollAnchorID {
            if canvas {
              let rowID: String?? = canvasGrid(minX: feedMinX).rows(itemsManager.feedPosts).first { $0.contains { $0.id == anchor } }.map(\.first?.id)
              if let rowID {
                doThisAfter(0.1) { proxy.scrollTo(rowID, anchor: .top) }
              }
            } else {
              doThisAfter(0.1) { proxy.scrollTo(anchor, anchor: .top) }
            }
          }
        }
        Task {
          await itemsManager.loadIfNeeded()
          await fetchFiltersIfNeeded()
          await restorePersistedScrollAnchorIfNeeded(proxy: proxy, canvas: canvas)
        }
      }
      .onChange(of: itemsManager.displayMode) { _, mode in
        if !restoredPersistedAnchor, mode == .items || mode == .endOfFeed {
          Task {
            await restorePersistedScrollAnchorIfNeeded(proxy: proxy, canvas: canvas)
          }
        }
      }
      .onChange(of: itemsManager.revealRequest) { _, request in
        guard let request else { return }
        if canvas {
          let rows = canvasGrid(minX: feedMinX).rows(itemsManager.feedPosts)
          if let row = rows.first(where: { $0.contains(where: { $0.id == request.postID }) }) {
            withAnimation { proxy.scrollTo(row.first?.id, anchor: .top) }
          }
        } else {
          proxy.scrollTo(request.postID, anchor: .top)
        }
      }
      .onChange(of: itemsManager.query) {
        Task { await refetch() }
      }
      .onGeometryChange(for: CGFloat?.self) { canvas ? $0.frame(in: .global).minX : nil } action: { newMinX in
        if let newMinX, feedMinX != newMinX {
          feedMinX = newMinX
        }
      }
      .background(FeedSurfaceSync(manager: itemsManager, contentWidth: contentWidth))
    }
  }
}

private struct FeedSurfaceSync: View {
  let manager: FeedItemsManager
  let contentWidth: Double
  @Default(.PostLinkDefSettings) private var postLinkDefSettings
  @Environment(\.windowMetrics) private var windowMetrics

  var body: some View {
    let _ = manager.surface = PostSurface(width: contentWidth, windowHeight: windowMetrics.size.height, displayScale: windowMetrics.displayScale, capsMediaHeight: postLinkDefSettings.maxMediaHeightScreenPercentage.isCap, posture: windowMetrics.duoPosture)
    Color.clear
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}

@MainActor
final class FeedRefresher {
  weak var manager: FeedItemsManager?

  func refresh() {
    Task { await manager?.reload() }
  }
}

extension RedditListingFeed {
  private func restorePersistedScrollAnchorIfNeeded(proxy: ScrollViewProxy, canvas: Bool) async {
    guard !restoredPersistedAnchor else { return }
    let generation = restoreAnchorGeneration
    guard Defaults[.BehaviorDefSettings].restoreReadingSession,
          let feedName = sessionFeedName,
          let accountID = RedditCredentialsManager.selectedAccountID,
          let snapshot = nav.readingSession(for: accountID),
          snapshot.feedName == feedName,
          let anchor = snapshot.scrollAnchorID,
          !anchor.isEmpty
    else {
      restoredPersistedAnchor = true
      return
    }
    guard !itemsManager.displayMode.isError, itemsManager.displayMode != .loading else {
      return
    }

    restoredPersistedAnchor = true
    var attempts = 0
    while !itemsManager.entities.contains(where: { $0.id == anchor }),
          itemsManager.canLoadMore,
          attempts < 3
    {
      attempts += 1
      await itemsManager.loadMore()
      guard restoreAnchorGeneration == generation,
            RedditCredentialsManager.selectedAccountID == accountID
      else { return }
      if itemsManager.displayMode.isError {
        restoredPersistedAnchor = false
        return
      }
    }
    guard restoreAnchorGeneration == generation,
          RedditCredentialsManager.selectedAccountID == accountID,
          itemsManager.entities.contains(where: { $0.id == anchor }) else { return }
    if canvas {
      let rowID: String?? = canvasGrid(minX: feedMinX).rows(itemsManager.feedPosts).first { $0.contains { $0.id == anchor } }.map(\.first?.id)
      if let rowID {
        doThisAfter(0.1) {
          guard restoreAnchorGeneration == generation,
                RedditCredentialsManager.selectedAccountID == accountID
          else { return }
          proxy.scrollTo(rowID, anchor: .top)
        }
      }
    } else {
      doThisAfter(0.1) {
        guard restoreAnchorGeneration == generation,
              RedditCredentialsManager.selectedAccountID == accountID
        else { return }
        proxy.scrollTo(anchor, anchor: .top)
      }
    }
  }

  private func canvasGrid(minX: CGFloat) -> CanvasGrid {
    var division: ClosedRange<CGFloat>?
    if let frame = windowMetrics.divisionFrame, frame.height > frame.width {
      division = (frame.minX - minX) ... (frame.maxX - minX)
    }
    return CanvasGrid(width: contentWidth, division: division)
  }

  private func canvasRows(grid: CanvasGrid, feedSnapshot: SubredditFeedDefSettings, settings: PostLinkDefSettings) -> some View {
    ForEach(grid.rows(itemsManager.feedPosts), id: \.first?.id) { row in
      CanvasRow(posts: row, grid: grid) { post in
        if let sub = post.helioData?.subreddit {
          CanvasTile(post: post, sub: sub, size: grid.tileSize, theme: selectedTheme.postLinks.theme, showSub: showSubInPosts, veil: veil(for: post, feedSnapshot: feedSnapshot, settings: settings), readOnScroll: settings.readOnScroll)
            .equatable()
            .onAppear {
              itemsManager.elementAppeared(entity: .post(post))
              itemsManager.rowShown(post.id)
            }
            .onDisappear { itemsManager.rowHidden(post.id) }
        }
      }
      .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: CanvasGrid.spacing, trailing: 0))
    }
  }

  private var sortSelection: Binding<SubListingSortOption>? {
    let manager = itemsManager
    guard let current = manager.sorting else { return nil }
    return Binding(get: { manager.sorting ?? current }, set: { [subreddit] in manager.selectSort($0, for: subreddit?.feed) })
  }

  private func actions(filters: [ShallowCachedFilter], compactByDefault: Bool) -> [ScreenAction] {
    var actions: [ScreenAction] = extraActions
    let manager = itemsManager
    if manager.query.search != nil {
      actions.append(.sortSearch(manager.searchSort) { manager.searchSort = $0 })
    } else if let sorting = sortSelection {
      actions.append(.sortPosts(sorting.wrappedValue) { sorting.wrappedValue = $0 })
    }
    if let subreddit {
      let feed = subreddit.feed
      let canBlurPerSub = supportsPerSubredditPreferences
      let currentBlur = feedDefSettings.blursNSFW(in: feed, globalDefault: postLinkDefSettings.blurNSFW)
      let canShowHidden = supportsShowHiddenForCurrentAccount
      let currentShowHidden = feedDefSettings.showHiddenPerSubreddit[feed] ?? false
      if offersFeedOptions(subreddit, filters: filters) {
        actions.append(.feedOptions(
          layout: feedDefSettings.layout(for: .feed(feed), compactByDefault: compactByDefault, posture: windowMetrics.duoPosture),
          layouts: PostLayout.available(for: feed),
          setLayout: { [windowMetrics] in Defaults[.SubredditFeedDefSettings].setLayout($0, for: feed, posture: windowMetrics.duoPosture) },
          filters: filters,
          selected: manager.selectedFilter,
          select: { manager.selectedFilter = $0 },
          blurNSFW: canBlurPerSub ? currentBlur : nil,
          toggleBlurNSFW: canBlurPerSub ? {
            Defaults[.SubredditFeedDefSettings].blurNSFWPerSubreddit[feed] = !currentBlur
          } : nil,
          showHidden: canShowHidden ? currentShowHidden : nil,
          toggleShowHidden: canShowHidden ? {
            Defaults[.SubredditFeedDefSettings].showHiddenPerSubreddit[feed] = !currentShowHidden
          } : nil,
        ))
      }
      if feed.community != nil {
        actions.append(.subredditInfo(subreddit, from: navPlace, nav: nav))
      }
    }
    return actions
  }
}

struct FeedSortMenu: View {
  @Binding var sorting: SubListingSortOption
  var title: LocalizedStringKey?

  var body: some View {
    Menu {
      Picker("Sort", selection: $sorting) {
        ForEach(SubListingSortOption.simple, id: \.self) { option in
          Label(option.meta.label, systemImage: option.meta.icon).tag(option)
        }
      }
      ForEach(SubListingSortOption.ranged, id: \.parent) { group in
        Picker(selection: $sorting) {
          ForEach(SubListingSortOption.TopListingSortOption.allCases, id: \.self) { range in
            Label(range.rawValue.capitalized, systemImage: range.icon).tag(group.option(range))
          }
        } label: {
          Label(group.parent.meta.label, systemImage: group.parent.meta.icon)
        }
        .pickerStyle(.menu)
      }
    } label: {
      if let title {
        HStack {
          Text(title).foregroundStyle(.primary)
          Spacer()
          Image(systemName: sorting.meta.icon).foregroundStyle(Color.accentColor)
        }
      } else {
        Label("Sort", systemImage: sorting.meta.icon)
      }
    }
  }
}

private struct FeedOptionsMenu: View {
  @Environment(\.windowMetrics) private var metrics
  @Environment(\.duoSingleView) private var duoSingleView
  @Environment(\.duoDirectory) private var duoDirectory
  @Environment(\.nav) private var nav
  @Environment(\.navPlace) private var navPlace
  var subreddit: Subreddit
  var canConfigurePerSubreddit: Bool
  var canShowHidden: Bool
  var filters: [ShallowCachedFilter]
  @Binding var selectedFilter: ShallowCachedFilter?

  @Default(.SubredditFeedDefSettings) private var subredditFeedDefSettings
  @Default(.PostLinkDefSettings) private var postLinkDefSettings

  private var feed: Feed {
    subreddit.feed
  }

  private var layout: Binding<PostLayout> {
    Binding {
      subredditFeedDefSettings.layout(for: .feed(feed), compactByDefault: postLinkDefSettings.compactMode.enabled, posture: metrics.duoPosture)
    } set: { value in
      subredditFeedDefSettings.setLayout(value, for: feed, posture: metrics.duoPosture)
    }
  }

  private var blurNSFW: Binding<Bool> {
    Binding {
      subredditFeedDefSettings.blursNSFW(in: feed, globalDefault: postLinkDefSettings.blurNSFW)
    } set: { newValue in
      subredditFeedDefSettings.blurNSFWPerSubreddit[feed] = newValue
    }
  }

  private var showHidden: Binding<Bool> {
    Binding {
      subredditFeedDefSettings.showHiddenPerSubreddit[feed] ?? false
    } set: { newValue in
      subredditFeedDefSettings.showHiddenPerSubreddit[feed] = newValue
    }
  }

  var body: some View {
    let flairs = filters.filter { $0.type == .flair }
    Menu {
      Picker("Post Layout", selection: layout) {
        ForEach(PostLayout.available(for: feed)) { layout in
          Label(layout.title, systemImage: layout.systemImage)
            .tag(layout)
        }
      }
      .pickerStyle(.inline)
      if metrics.duoPosture != nil {
        Menu("Layouts by Posture", systemImage: "rectangle.split.2x1") {
          ForEach(DuoPosture.allCases, id: \.self) { posture in
            Picker(posture.title, selection: $subredditFeedDefSettings.duoLayouts[posture.rawValue]) {
              Text("Use Feed Layout").tag(PostLayout?.none)
              ForEach(PostLayout.allCases) { choice in
                Label(choice.title, systemImage: choice.systemImage).tag(Optional(choice))
              }
            }.pickerStyle(.menu)
          }
        }
      }
      if let duoDirectory, navPlace == .posts(.feed) {
        Toggle("Browse Communities", systemImage: "sidebar.left", isOn: duoDirectory)
      }
      if let duoSingleView {
        Section {
          Toggle("Single View", systemImage: "rectangle", isOn: duoSingleView)
        }
      }
      if canConfigurePerSubreddit || canShowHidden {
        Section("Subreddit") {
          if #unavailable(iOS 27.0), let community = feed.community {
            Button("About r/\(subreddit.name ?? community)", systemImage: "info.circle") {
              nav.to(.subredditInfo(subreddit), from: navPlace)
            }
          }
          if canConfigurePerSubreddit {
            Toggle(isOn: blurNSFW) {
              Label("Blur NSFW", systemImage: blurNSFW.wrappedValue ? "eye.slash" : "eye")
            }
          }
          if canShowHidden {
            Toggle(isOn: showHidden) {
              Label("Include Hidden Posts", systemImage: showHidden.wrappedValue ? "eye.fill" : "eye.slash")
            }
          }
        }
      }
      if !flairs.isEmpty || selectedFilter != nil {
        var seen = Set<String>()
        let options = flairs.filter { seen.insert($0.text).inserted }
        Picker("Flair", selection: Binding(
          get: { selectedFilter?.text },
          set: { text in selectedFilter = options.first { $0.text == text } },
        )) {
          Label("All posts", systemImage: "square.stack")
            .tag(String?.none)
          ForEach(options, id: \.text) { filter in
            Text(filter.text)
              .tag(Optional(filter.text))
          }
        }
        .pickerStyle(.inline)
      }
    } label: {
      Label("Filter", systemImage: selectedFilter == nil ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
    }
    .accessibilityLabel("Filter and view options")
    .accessibilityValue(selectedFilter.map { "Showing \($0.text)" } ?? "")
  }
}

struct FeedRowLifecycle: ViewModifier {
  let manager: FeedItemsManager
  let entity: RedditEntityType
  @State private var visible = false
  @State private var prefetch: FeedImagePrefetches.Window?

  func body(content: Content) -> some View {
    let requests = visible ? manager.imageRequests(near: entity.id) : []
    content
      .onAppear {
        manager.elementAppeared(entity: entity)
        manager.rowShown(entity.id)
      }
      .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
      .onChange(of: requests.map(ImageCacheKey.init(request:)), initial: true) {
        let replacement = manager.prefetchImages(requests)
        prefetch?.cancel()
        prefetch = replacement
      }
      .onDisappear {
        visible = false
        prefetch?.cancel()
        prefetch = nil
        manager.rowHidden(entity.id)
      }
  }
}

private extension View {
  func smallTitleOnMac() -> some View {
    #if targetEnvironment(macCatalyst)
      navigationBarTitleDisplayMode(.inline)
    #else
      self
    #endif
  }
}

struct DropsFilteredPosts: ViewModifier {
  let manager: FeedItemsManager
  @Default(.ContentFilterDefSettings) private var contentFilterSettings

  private struct Snapshot: Equatable {
    let subreddits: Set<SubredditName>
    let content: ContentFilterDefSettings
    let hiddenPosts: Set<String>
    let blockedAuthors: Set<String>
  }

  func body(content: Content) -> some View {
    let hidden = HiddenContent.shared.snapshot
    let snapshot = Snapshot(subreddits: UserCollectionsStore.shared.filteredSubredditNames, content: contentFilterSettings, hiddenPosts: hidden.postIDs.union(hidden.unhiddenIDs.map { "-" + $0 }), blockedAuthors: hidden.authors)
    content.onChange(of: snapshot) {
      Task { await manager.dropFilteredPosts() }
    }
  }
}
