import Defaults
import SwiftData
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
  var forceRefresh: Binding<Bool>?
  @Default(.GeneralDefSettings) private var generalDefSettings

  private var selectedAuthorization: RedditCredential.AuthorizationID? {
    RedditCredentialsManager.shared.selectedCredential(id: generalDefSettings.redditCredentialSelectedID)?.authorizationID
  }

  init(feedId: String, showSubInPosts: Bool = false, title: String, theme: ThemeBG, fetch: @escaping FeedItemsManager.ItemsFetchFn, @ViewBuilder header: @escaping () -> Header = { EmptyView() }, @ViewBuilder footer: @escaping () -> Footer = { EmptyView() }, initialSorting: SubListingSortOption? = nil, disableSearch: Bool = true, subreddit: Subreddit? = nil, sessionFeedName: String? = nil, forceRefresh: Binding<Bool>? = nil, hideReadPosts: Bool = false, hideFilteredSubreddits: Bool = false, hideFilteredContent: Bool = false, moderationApplies: @escaping @MainActor () -> Bool = { true }, hidesUnhidden: @escaping @MainActor () -> Bool = { false }, extraActions: [ScreenAction] = [], stateOwner: AnyObject? = nil, onRefresh: (() async -> Void)? = nil) {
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
    self.sessionFeedName = sessionFeedName ?? subreddit.flatMap { ReadingSessionStore.feedIdentifier(for: .reddit(.subFeed($0))) }
    self.disableSearch = disableSearch
    self.forceRefresh = forceRefresh
    self.fetch = fetch
    let includesHiddenPosts: @MainActor () -> Bool = { [subreddit] in
      guard let subreddit,
            subreddit.feed.community != nil,
            let credential = RedditCredentialsManager.shared.selectedCredential,
            !credential.isWebSession
      else { return false }
      return CachedDefaults[.SubredditFeedDefSettings].showHiddenPerSubreddit[subreddit.feed] ?? false
    }
    let make = { FeedItemsManager(sorting: initialSorting, hideReadPosts: hideReadPosts, hideFilteredSubreddits: hideFilteredSubreddits, hideFilteredContent: hideFilteredContent, moderationApplies: moderationApplies, hidesUnhidden: hidesUnhidden, includesHiddenPosts: includesHiddenPosts, fetchFn: fetch) }
    self._lease = .init(initialValue: stateOwner.map { ScreenStates.shared.lease("feed", owner: $0, make: make) } ?? ScreenStateLease(unshared: make()))
    self._filters = FetchRequest<CachedFilter>(sortDescriptors: [NSSortDescriptor(key: "text", ascending: true)], predicate: CachedFilter.predicate(for: subreddit?.feed.community), animation: .default)
  }

  @FetchRequest private var filters: FetchedResults<CachedFilter>

  @SilentState private var fetchedFilters: Bool = false

  @State private var lease: ScreenStateLease<FeedItemsManager>
  private var itemsManager: FeedItemsManager {
    lease.model
  }

  @State private var searchPresented = false
  @State private var titleRowVisible = true
  @FocusState private var searchFocused: Bool
  @State private var feedMinX: CGFloat = 0
  @State private var restoredPersistedAnchor = false
  @State private var restoreAnchorGeneration: UInt64 = 0

  @Environment(\.useTheme) private var selectedTheme
  @Environment(\.contentWidth) private var contentWidth
  @Environment(\.navColumn) private var navColumn
  @Environment(\.windowMetrics) private var windowMetrics
  @Environment(\.paneHingeEdges) private var paneHingeEdges
  @Environment(\.screenStateScope) private var screenStateScope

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
    await subreddit.fetchAndCacheFlairs()
  }

  private var supportsShowHiddenForCurrentAccount: Bool {
    guard subreddit?.feed.community != nil, let credential = RedditCredentialsManager.shared.selectedCredential else { return false }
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
  }

  private var reloadKey: ReloadKey {
    ReloadKey(authorization: selectedAuthorization, showHidden: effectiveShowHidden)
  }

  private var effectiveShowHidden: Bool {
    guard supportsShowHiddenForCurrentAccount, let subreddit else { return false }
    return feedDefSettings.showHiddenPerSubreddit[subreddit.feed] ?? false
  }

  private func rowSettings(for post: Post, feedSnapshot: SubredditFeedDefSettings, base: PostLinkDefSettings) -> PostLinkDefSettings {
    base.withBlurNSFW(feedSnapshot.blursNSFW(for: post.data, listedIn: subreddit?.feed, globalDefault: base.blurNSFW))
  }

  @ViewBuilder
  private var feedErrorSection: some View {
    let gatedWarning = (subreddit?.name).flatMap { GatedSubredditStore.shared.warning(for: $0, authorization: selectedAuthorization) }
    Section {
      VStack(spacing: 10) {
        if let warning = gatedWarning {
          Label("Content Warning", systemImage: "exclamationmark.triangle.fill")
            .font(.headline)
            .foregroundStyle(.orange)
          Text(warning.message)
            .multilineTextAlignment(.center)
            .font(.subheadline)
          HStack(spacing: 12) {
            if let webURL = warning.webURL {
              Button("Open on Reddit", systemImage: "safari") {
                nav.openWebFallback(webURL, from: navColumn, source: .contentWarning)
              }
              .buttonStyle(.actionSecondary)
            }
            Button("Reload", systemImage: "arrow.clockwise") {
              Task { await itemsManager.retry() }
            }
            .buttonStyle(.actionSecondary)
          }
        } else {
          if let limitedUntil = RedditRateLimit.shared.limitedUntil(account: RedditAPI.accountID(nil), authorization: RedditAPI.accountAuthorization(nil), host: nil) {
            Text(RedditRateLimit.retryText(until: limitedUntil))
              .multilineTextAlignment(.center)
          } else if let suspension = RedditCredentialsManager.profile.suspensionMessage {
            Text(suspension)
              .multilineTextAlignment(.center)
          } else {
            Text("There was an error")
          }

          Button("Manually reload", systemImage: "arrow.clockwise") {
            Task { await itemsManager.retry() }
          }
          .buttonStyle(.actionSecondary)
        }
      }
      .frame(maxWidth: .infinity)
      .compositingGroup()
      .opacity(gatedWarning != nil ? 1 : 0.5)
      .id("error-load-more-manual")
    }
  }

  var body: some View {
    let _ = itemsManager.contentWidth = contentWidth
    let shallowCachedFilters = filters.map { $0.getShallow() }
    let feedSnapshot = feedDefSettings
    let postLinkSettings = postLinkDefSettings
    let isThereDivider = selectedTheme.postLinks.divider.style != .no
    let paddingH = selectedTheme.postLinks.theme.outerHPadding
    let paddingV = selectedTheme.postLinks.spacing / (isThereDivider ? 4 : 2)
    let compactByDefault = postLinkSettings.compactMode.enabled
    let canvas = subreddit.map { feedSnapshot.layout(for: .feed($0.feed), compactByDefault: compactByDefault) } == .canvas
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
            Text("Nothing around here :(")
              .frame(maxWidth: .infinity)
          case .error, .endOfFeed, .items, .onlyHiddenPosts:
            if canvas {
              Section {
                canvasRows(grid: canvasGrid(minX: feedMinX), feedSnapshot: feedSnapshot, settings: postLinkSettings)
              }
            }
            Section {
              ForEach(canvas ? [] : itemsManager.entities) { el in
                Group {
                  switch el {
                  case let .post(post):
                    if let helioData = post.helioData {
                      let compact = feedSnapshot.layout(for: helioData.layoutScope, compactByDefault: compactByDefault) == .compact
                      PostLink(id: post.id, theme: selectedTheme.postLinks, showSub: showSubInPosts, compact: compact, contentWidth: contentWidth, defSettings: rowSettings(for: post, feedSnapshot: feedSnapshot, base: postLinkSettings))
                        .environment(\.contextPost, post)
                        .environment(\.contextSubreddit, helioData.subreddit)
                        .environment(\.contextPostHelioData, helioData)
                        .listRowInsets(EdgeInsets(top: paddingV, leading: paddingH, bottom: paddingV, trailing: paddingH))

                      if isThereDivider {
                        Group {
                          if compact, paddingH == 0 {
                            selectedTheme.lists.dividersColors()
                              .frame(height: 0.5)
                              .padding(.leading, selectedTheme.postLinks.theme.innerPadding.horizontal)
                              .background(selectedTheme.postLinks.theme.bg.color())
                          } else {
                            NiceDivider(divider: selectedTheme.postLinks.divider)
                          }
                        }
                        .id("\(post.id)-divider")
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                      }
                    }
                  case let .subreddit(sub):
                    SubredditLink(sub: sub)
                      .listRowInsets(EdgeInsets())
                  case .multi: EmptyView()
                  case let .comment(comment):
                    VStack(spacing: 8) {
                      ShortCommentPostLink(comment: comment)
                        .padding(.horizontal, 12)
                      if let commentHelioData = comment.helioData {
                        CommentLink(showReplies: false, comment: comment, commentHelioData: commentHelioData, children: comment.childrenHelio)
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
                        nav.to(.reddit(.postHighlighted(Post(id: postID.bareID, subreddit: data.subreddit), comment.identity)), from: navColumn)
                      }
                    }
                    .listRowInsets(EdgeInsets(top: paddingV, leading: paddingH, bottom: paddingV, trailing: paddingH))
                  case let .user(user):
                    UserLink(user: user)
                      .listRowInsets(EdgeInsets())
                  case let .message(message):
                    MessageLink(message: message)
                      .listRowInsets(EdgeInsets())
                  }
                }
                .onAppear {
                  itemsManager.elementAppeared(entity: el)
                  itemsManager.rowShown(el.id)
                }
                .onDisappear {
                  itemsManager.elementDisappeared(entity: el)
                  itemsManager.rowHidden(el.id)
                }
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

            if itemsManager.displayMode.isError {
              feedErrorSection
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
      .toolbar {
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
              feed: subreddit.feed,
              canConfigurePerSubreddit: supportsPerSubredditPreferences,
              canShowHidden: supportsShowHiddenForCurrentAccount,
              filters: shallowCachedFilters,
              selectedFilter: Bindable(itemsManager).selectedFilter,
            )
          }
        }
        if ScreenAction.showsInNavigationBar, let sub = subreddit, let data = sub.data {
          ToolbarSpacer(.fixed, placement: .topBarTrailing)
          ToolbarItem(placement: .topBarTrailing) {
            Button {
              nav.to(.reddit(.subInfo(sub)), from: navColumn)
            } label: {
              SubredditIcon(subredditIconKit: data.subredditIconKit)
            }
            .accessibilityLabel("About r/\(sub.name?.name ?? "")")
          }
        }
      }
      .relayoutPosts({ itemsManager.entities.compactMap {
        if case let .post(post) = $0 {
          post
        } else {
          nil
        }
      } }, contentWidth: contentWidth, theme: selectedTheme)
      .refreshable { await refetch() }
      .feedCommandTarget(CommandTargets.Target(
        kind: .feed,
        column: navColumn,
        refresh: { Task { await refetch() } },
        focusSearch: disableSearch ? nil : {
          searchPresented = true
          searchFocused = true
        },
        posts: { itemsManager.entities.compactMap {
          if case let .post(post) = $0 {
            post
          } else {
            nil
          }
        } },
        canLoadMore: { itemsManager.canLoadMore },
        loadMore: { await itemsManager.loadMore() },
        actions: actions(filters: shallowCachedFilters, compactByDefault: compactByDefault),
      ))
      .onChange(of: reloadKey) { oldValue, newValue in
        if oldValue.authorization != newValue.authorization {
          restoreAnchorGeneration &+= 1
          restoredPersistedAnchor = false
        }
        Task { await refetch(clearItems: true) }
      }
      .onChange(of: feedDefSettings.chunkLoadSize) { itemsManager.chunkSize = $1 }
      .modifier(DropsFilteredPosts(manager: itemsManager))
      .onChange(of: forceRefresh?.wrappedValue) { newValue in
        if newValue == true {
          Task {
            await refetch()
            forceRefresh?.wrappedValue = false
          }
        }
      }
      .onScrollPhaseChange { oldPhase, phase in
        if phase == .interacting || phase == .decelerating {
          restoreAnchorGeneration &+= 1
        }
        if phase == .idle, oldPhase != .idle {
          itemsManager.saveScrollAnchor()
          if Defaults[.BehaviorDefSettings].restoreReadingSession,
             let feedName = sessionFeedName,
             let accountID = Defaults[.GeneralDefSettings].redditCredentialSelectedID
          {
            ReadingSessionStore.updateScrollAnchor(itemsManager.scrollAnchorID, forFeed: feedName, accountID: accountID)
          }
        }
      }
      .onAppear {
        lease.adopt(in: screenStateScope)
        if lease.takeHandedOver() {
          itemsManager.replaceFetch(fetch, moderationApplies: moderationApplies, hidesUnhidden: hidesUnhidden)
          if let anchor = itemsManager.scrollAnchorID {
            if canvas {
              let rowID: String?? = canvasGrid(minX: feedMinX).rows(canvasPosts).first { $0.contains { $0.id == anchor } }.map(\.first?.id)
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
        if let request, !canvas {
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
      .background(FeedWindowHeightSync(manager: itemsManager))
    }
  }
}

private struct FeedWindowHeightSync: View {
  let manager: FeedItemsManager
  @Environment(\.windowMetrics) private var windowMetrics

  var body: some View {
    let _ = manager.windowHeight = windowMetrics.size.height
    Color.clear
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}

extension RedditListingFeed {
  private func restorePersistedScrollAnchorIfNeeded(proxy: ScrollViewProxy, canvas: Bool) async {
    guard !restoredPersistedAnchor else { return }
    let generation = restoreAnchorGeneration
    guard Defaults[.BehaviorDefSettings].restoreReadingSession,
          let feedName = sessionFeedName,
          let accountID = Defaults[.GeneralDefSettings].redditCredentialSelectedID,
          let snapshot = ReadingSessionStore.load(accountID: accountID),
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
            Defaults[.GeneralDefSettings].redditCredentialSelectedID == accountID
      else { return }
      if itemsManager.displayMode.isError {
        restoredPersistedAnchor = false
        return
      }
    }
    guard restoreAnchorGeneration == generation,
          Defaults[.GeneralDefSettings].redditCredentialSelectedID == accountID,
          itemsManager.entities.contains(where: { $0.id == anchor }) else { return }
    if canvas {
      let rowID: String?? = canvasGrid(minX: feedMinX).rows(canvasPosts).first { $0.contains { $0.id == anchor } }.map(\.first?.id)
      if let rowID {
        doThisAfter(0.1) {
          guard restoreAnchorGeneration == generation,
                Defaults[.GeneralDefSettings].redditCredentialSelectedID == accountID
          else { return }
          proxy.scrollTo(rowID, anchor: .top)
        }
      }
    } else {
      doThisAfter(0.1) {
        guard restoreAnchorGeneration == generation,
              Defaults[.GeneralDefSettings].redditCredentialSelectedID == accountID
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

  private var canvasPosts: [Post] {
    itemsManager.entities.compactMap { entity -> Post? in
      if case let .post(post) = entity {
        post
      } else {
        nil
      }
    }
  }

  private func canvasRows(grid: CanvasGrid, feedSnapshot: SubredditFeedDefSettings, settings: PostLinkDefSettings) -> some View {
    ForEach(grid.rows(canvasPosts), id: \.first?.id) { row in
      CanvasRow(posts: row, grid: grid) { post in
        if let sub = post.helioData?.subreddit {
          let effectiveBlur = feedSnapshot.blursNSFW(for: post.data, listedIn: subreddit?.feed, globalDefault: settings.blurNSFW)
          CanvasTile(post: post, sub: sub, size: grid.tileSize, theme: selectedTheme.postLinks.theme, showSub: showSubInPosts, blurNSFW: effectiveBlur, blurSpoiler: settings.blurNSFW, readOnScroll: settings.readOnScroll)
            .equatable()
            .onAppear {
              itemsManager.elementAppeared(entity: .post(post), prefetchMedia: false)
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
          layout: feedDefSettings.layout(for: .feed(feed), compactByDefault: compactByDefault),
          layouts: PostLayout.available(for: feed),
          setLayout: { Defaults[.SubredditFeedDefSettings].layouts[feed] = $0 },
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
      if subreddit.data != nil {
        actions.append(.subredditInfo(subreddit, column: navColumn, nav: nav))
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
  var feed: Feed
  var canConfigurePerSubreddit: Bool
  var canShowHidden: Bool
  var filters: [ShallowCachedFilter]
  @Binding var selectedFilter: ShallowCachedFilter?

  @Default(.SubredditFeedDefSettings) private var subredditFeedDefSettings
  @Default(.PostLinkDefSettings) private var postLinkDefSettings

  private var layout: Binding<PostLayout> {
    Binding {
      subredditFeedDefSettings.layout(for: .feed(feed), compactByDefault: postLinkDefSettings.compactMode.enabled)
    } set: {
      subredditFeedDefSettings.layouts[feed] = $0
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
      if canConfigurePerSubreddit || canShowHidden {
        Section("Subreddit") {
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
