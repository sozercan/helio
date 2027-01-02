import Defaults
import SwiftUI

struct PostView: View, Equatable {
  static func == (lhs: PostView, rhs: PostView) -> Bool {
    lhs.post == rhs.post && lhs.subreddit == rhs.subreddit
  }

  var post: Post
  var subreddit: Subreddit
  var forceCollapse: Bool
  var isPreview: Bool
  @Default(.PostPageDefSettings) private var defSettings
  @Default(.CommentsSectionDefSettings) var commentsSectionDefSettings
  @Default(.CommentLinkDefSettings) private var commentLinkDefSettings
  @Environment(\.useTheme) private var selectedTheme
  @Environment(\.globalLoaderStart) private var globalLoaderStart
  @Environment(\.globalLoaderDismiss) private var globalLoaderDismiss
  @Environment(\.windowMetrics) private var windowMetrics
  @Environment(\.navPlace) private var navPlace
  @Environment(\.nav) private var nav
  @Environment(\.duoShowsSource) private var showsSource
  @Environment(\.duoSource) private var source
  @Environment(\.duoExpand) private var expand
  private let screenState: ScreenState
  @State private var kept: KeptModel<PostSession>
  private var session: PostSession {
    kept.model
  }

  var highlightID: ThingID? {
    session.highlightID
  }

  private var hideElements: Bool {
    get { session.hideElements }
    nonmutating set { session.hideElements = newValue }
  }

  private var sort: CommentSortOption {
    session.sort
  }

  private func selectSort(_ sort: CommentSortOption) {
    let changed = sort != session.sort
    session.selectSort(sort, for: post.id)
    if changed {
      updatePost()
    }
  }

  private var commentsLoad: CommentsLoad {
    session.commentsLoad
  }

  private var topVisibleCommentId: String? {
    get { session.topVisibleCommentId }
    nonmutating set { session.topVisibleCommentId = newValue }
  }

  private var thread: CommentThread {
    session.thread
  }

  @Environment(\.replyModal) private var replies
  @State private var commentRevealer = CommentRevealer()
  @State private var awaitsHighlight = false

  init(post: Post, subreddit: Subreddit, forceCollapse: Bool = false, isPreview: Bool = false, highlightID: ThingID? = nil, state: ScreenState = ScreenState()) {
    self.post = post
    self.screenState = state
    self.subreddit = subreddit
    self.forceCollapse = forceCollapse
    self.isPreview = isPreview

    let sort = Self.initialSort(for: post)
    let awaitsSuggestedSort = Self.awaitsSuggestedSort(for: post)
    #if targetEnvironment(macCatalyst)
      let startHidden = false
    #else
      let startHidden = true
    #endif
    _kept = State(initialValue: state.keep { PostSession(account: .selected, sort: sort, awaitsSuggestedSort: awaitsSuggestedSort, hideElements: startHidden, highlightID: highlightID) })
  }

  private var surface: PostSurface {
    PostSurface(width: min(windowMetrics.contentWidth, ReadableWidth.max), windowHeight: windowMetrics.size.height, displayScale: windowMetrics.displayScale)
  }

  static func initialSort(for post: Post) -> CommentSortOption {
    let settings = CachedDefaults[.CommentsSectionDefSettings]
    let suggested = settings.usesSuggestedSort ? post.data?.suggestedSort : nil
    return savedSort(for: post) ?? suggested ?? settings.preferredSort
  }

  static func awaitsSuggestedSort(for post: Post) -> Bool {
    post.data == nil && savedSort(for: post) == nil && CachedDefaults[.CommentsSectionDefSettings].usesSuggestedSort
  }

  private static func savedSort(for post: Post) -> CommentSortOption? {
    let settings = CachedDefaults[.PostPageDefSettings]
    return settings.perPostSort ? settings.postSorts[post.id] : nil
  }

  func asyncFetch(refreshing: Bool = false, full: Bool = true, savesCount: Bool = true, proxy: ScrollViewProxy? = nil, takesPrefetch: Bool = false) async {
    let request = commentsLoad.begin()
    let opened = session.account
    let account = refreshing || opened?.credential == nil ? ScreenAccount.selected : opened
    let full = full || account != opened
    let commentID = highlightID
    let showsAtOnce = commentID == nil
    guard let credential = account?.credential else {
      session.finishLoading(.notSignedIn, showsAtOnce: showsAtOnce)
      return
    }
    let prefetch = PostCommentsPrefetch.shared
    let result = await session.loadThread(commentID: commentID, data: { post.data }, isCurrent: { commentsLoad.isCurrent(request) }, fetch: { sort, again in
      let prefetched = takesPrefetch && !isPreview && !again ? prefetch.take(prefetch.request(account: account?.authorization, postID: post.id, commentID: commentID, sort: sort), for: commentsLoad) : nil
      return await post.refreshPost(account: credential, commentID: commentID, sort: sort, subreddit: subreddit.feed.community?.name, full: full && !again, surface: surface, prefetched: prefetched, appliesDetails: { [commentsLoad] in commentsLoad.isCurrent(request) })
    })
    guard commentsLoad.isCurrent(request) else { return }
    let loaded: CommentThread
    switch result {
    case let .success(thread):
      loaded = thread
    case let .failure(failure):
      session.finishLoading(failure, showsAtOnce: showsAtOnce)
      return
    }
    session.finishLoading(showsAtOnce: showsAtOnce)
    session.account = account
    session.thread = loaded
    post.helioData?.openThreads.add(loaded)
    Task(priority: .utility) {
      await RedditAPI.shared.updateCommentsWithAvatar(comments: loaded.comments, avatarSize: selectedTheme.comments.theme.badge.avatar.size)
    }
    if savesCount {
      post.saveCommentsCount()
    }
    if let proxy, !hideElements {
      doThisAfter(0.1) { scrollToHighlight(proxy) }
    }
  }

  @discardableResult
  func scrollToHighlight(_ proxy: ScrollViewProxy) -> Bool {
    guard let highlightID else { return false }
    guard !session.scrolled else { return true }
    guard let rowID = CommentTree.rows(for: thread).first(where: { $0.comment?.identity == highlightID })?.id else { return false }
    withAnimation(spring) {
      proxy.scrollTo(rowID, anchor: .center)
    }
    return true
  }

  static func navigationTitles(_ data: PostData?) -> (title: String, subtitle: String) {
    guard let data else { return ("", "") }
    return (data.subreddit_name_prefixed, String(localized: "\(data.num_comments) comments"))
  }

  func updatePost() {
    Task(priority: .userInitiated) { await asyncFetch() }
  }

  private func retryComments(_ proxy: ScrollViewProxy) {
    Task.immediate(priority: .userInitiated) { await asyncFetch(full: post.data == nil, proxy: proxy) }
  }

  private func refresh() {
    Task(priority: .userInitiated) { await asyncFetch(refreshing: true) }
  }

  var body: some View {
    let (navTitle, navSubtitle) = Self.navigationTitles(post.data)
    let showsInlineActions = !defSettings.floatingActions && !isPreview
    ScrollViewReader { proxy in
      List {
        Group {
          Section {
            if !showsSource, let helioData = post.helioData {
              PostContent(post: post, helioData: helioData, forceCollapse: forceCollapse, showsScore: !showsInlineActions, presentation: screenState.postPresentation)
                .environment(\.discussionState, screenState)
            }

            if showsInlineActions {
              PostFloatingPill(post: post, showUpVoteRatio: defSettings.showUpVoteRatio, inline: true)
                .listRowInsets(EdgeInsets(top: 0, leading: selectedTheme.posts.padding.horizontal, bottom: 0, trailing: selectedTheme.posts.padding.horizontal))
            }
          }
          .listRowBackground(Color.clear)

          if !hideElements {
            PostReplies(commentsLoad: commentsLoad, post: post, highlightID: highlightID, commentSwipeActions: commentLinkDefSettings.swipeActions, thread: thread, session: session, retry: { retryComments(proxy) })
          }

          if highlightID != nil {
            Section {
              Button {
                globalLoaderStart("Loading full post...")
                withAnimation {
                  session.highlightID = nil
                }
                withAnimation(spring) {
                  proxy.scrollTo("post-content", anchor: .bottom)
                }
                Task(priority: .userInitiated) {
                  await asyncFetch(full: post.data == nil, proxy: proxy)
                  globalLoaderDismiss()
                }
              } label: {
                HStack {
                  Image(systemName: "arrow.up.left.and.arrow.down.right")
                  Text("View full conversation")
                }
              }
            }
            .listRowBackground(Color.primary.opacity(0.1))
          }
        }
        .listRowSeparator(.hidden)
      }
      .touchScrollIndicators(.never)
      .themedListBG(selectedTheme.posts.bg)
      .transition(.opacity)
      .environment(\.defaultMinListRowHeight, 1)
      .listStyle(.plain)
      .refreshable {
        await asyncFetch(refreshing: true)
      }
      .environment(\.commentSearchFocusID, session.findingInComments ? session.findFocusID : nil)
      .environment(\.revealComment, commentRevealer)
      .environment(\.commentSort, sort)
      .onAppear { commentRevealer.proxy = proxy }
      .retriesWhenConnectionReturns(if: { session.canRetryByItself(as: session.account?.credential) }, retry: { retryComments(proxy) })
      .safeAreaBar(edge: .bottom) {
        if !isPreview {
          if session.findingInComments {
            findBar(proxy: proxy)
          } else {
            bottomBar(proxy: proxy)
          }
        }
      }
      .navigationTitle(navTitle)
      .navigationSubtitle(navSubtitle)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if navPlace == .posts(.post), source != nil || expand != nil, nav[.posts].postPath.isEmpty {
          ToolbarItem(placement: .topBarLeading) { DuoPostMenu(post: post, state: screenState) }
        }
        Toolbar(hideElements: hideElements, subreddit: subreddit, sort: Binding(get: { sort }, set: selectSort), place: navPlace, findInComments: startFinding, setCollapsed: setCollapsed)
      }
      .onChange(of: commentsLoad.loaded) { _, loaded in
        guard loaded, awaitsHighlight, !hideElements else { return }
        awaitsHighlight = false
        doThisAfter(0.1) { scrollToHighlight(proxy) }
      }
      .onScrollPhaseChange { oldPhase, phase, context in
        if phase == .interacting {
          session.readerScrolled()
        } else if phase == .idle, oldPhase != .idle {
          let geometry = context.geometry
          session.saveScrollAnchor(atTop: geometry.contentOffset.y + geometry.contentInsets.top <= 1)
        }
      }
      .onAppear {
        let handedOver = kept.takesOverOnAppear()
        let anchor = handedOver ? session.scrollAnchorRowID() : nil
        if handedOver, !hideElements, anchor != nil || session.scrolled {
          if let anchor {
            doThisAfter(0.1) { proxy.scrollTo(anchor, anchor: .top) }
          }
        } else {
          if handedOver, highlightID != nil, !commentsLoad.loaded {
            awaitsHighlight = true
          }
          let showsBesideFeed = nav.activeTab == .posts && navPlace == .posts(.post) && nav[.posts].showsPostBesideFeed
          if showsBesideFeed || !hideElements {
            hideElements = false
            if highlightID != nil, !scrollToHighlight(proxy) {
              awaitsHighlight = !commentsLoad.loaded
              doThisAfter(0.1) {
                if !scrollToHighlight(proxy) {
                  withAnimation { proxy.scrollTo("loading-comments") }
                }
              }
            }
          } else {
            doThisAfter(0.5) {
              hideElements = false
              doThisAfter(0.1) {
                if highlightID != nil, !scrollToHighlight(proxy) {
                  withAnimation { proxy.scrollTo("loading-comments") }
                }
              }
            }
          }
        }
        post.layoutIfNeeded(on: surface)
        if !commentsLoad.started {
          session.snapshotSeenComments(post.helioData?.read?.commentIDs)
          Task(priority: .userInitiated) { await asyncFetch(full: post.data == nil, savesCount: false, proxy: proxy, takesPrefetch: true) }
        }

        post.saveCommentsCount()

        Task(priority: .utility) {
          if post.helioData?.layoutScope == .feed(subreddit.feed) {
            await subreddit.loadIfNeeded(account: session.account?.credential)
          }
        }
      }
      .commandTarget(isPreview ? nil : CommandTargets.Target(kind: .post, place: navPlace, refresh: refresh, focusSearch: hideElements ? nil : startFinding, post: post, reply: { replies.subject = .init(target: .post(post), account: session.account) }, vote: { [session] action in await post.vote(action, account: session.account?.credential) }, actions: actions), updatingWith: ObjectIdentifier(post))
      .overlayPreferenceValue(CommentUtils.AnchorsKey.self) { anchors in
        GeometryReader { geometryReader in
          let top = CommentUtils.shared.topCommentRow(of: anchors, in: geometryReader)
          Color.clear
            .onChange(of: top, initial: true) { _, newTop in
              topVisibleCommentId = newTop
            }
        }
        .allowsHitTesting(false)
      }
    }
    .environment(\.screenAccount, session.account)
  }

  private var actions: [ScreenAction] {
    var actions: [ScreenAction] = []
    if !hideElements {
      actions.append(.sortComments(sort, jumpMode: jumpMode, setCollapsed: setCollapsed, set: selectSort))
      actions.append(.findInComments(startFinding))
    }
    if subreddit.feed.community != nil {
      actions.append(.subredditInfo(subreddit, from: navPlace, nav: nav))
    }
    return actions
  }

  private var jumpMode: CommentSkipperMode? {
    commentsSectionDefSettings.commentSkipper ? commentsSectionDefSettings.commentSkipperMode : nil
  }

  private func setCollapsed(_ collapsed: Bool) {
    CommentJumpNavigator.setThreadsCollapsed(collapsed, in: thread)
  }

  private func startFinding() {
    withAnimation { session.findingInComments = true }
  }

  private struct FindKey: Equatable {
    let query: String
    let version: Int
  }

  private func findBar(proxy: ScrollViewProxy) -> some View {
    let matches = session.findMatches
    return CommentSearchBar(
      query: Bindable(session).findQuery,
      position: session.findFocusID.flatMap { matches.firstIndex(of: $0) },
      matchCount: matches.count,
      step: { direction in stepFind(matches: matches, direction: direction, proxy: proxy) },
      done: {
        withAnimation {
          session.findingInComments = false
          session.findFocusID = nil
          session.findQuery = ""
          session.findMatches = []
        }
      },
    )
    .padding(.horizontal, 12)
    .padding(.bottom, 8)
    .onChange(of: session.findQuery) {
      session.findFocusID = nil
      session.findMatches = []
    }
    .task(id: FindKey(query: session.findQuery, version: CommentSearch.contentVersion(of: thread))) {
      let query = session.findQuery
      guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        session.findMatches = []
        return
      }
      try? await Task.sleep(for: .milliseconds(150))
      guard !Task.isCancelled else { return }
      let entries = CommentSearch.snapshot(of: thread)
      let matches = await Task.detached(priority: .userInitiated) { CommentSearch.matches(in: entries, query: query) }.value
      guard !Task.isCancelled else { return }
      session.findMatches = matches
    }
  }

  private func stepFind(matches: [String], direction: Int, proxy: ScrollViewProxy) {
    guard let next = CommentJumpNavigator.step(targets: matches, orderedIDs: matches, currentID: session.findFocusID, direction: direction) else { return }
    for collapsed in CommentSearch.collapsedComments(revealing: next, in: thread) {
      collapsed.helioData?.userCollapse = false
    }
    session.findFocusID = next
    doThisAfter(0.05) {
      withAnimation(spring) { proxy.scrollTo(next, anchor: .center) }
    }
  }

  @ViewBuilder
  private func bottomBar(proxy: ScrollViewProxy) -> some View {
    let inlineActions = !defSettings.floatingActions
    let showSkipper = commentsSectionDefSettings.commentSkipper
    let skipperOnLeft = !inlineActions || commentLinkDefSettings.jumpNextCommentButtonLeft
    let activeUsername = session.account?.user?.name
    if showSkipper || !inlineActions {
      GlassEffectContainer(spacing: 12) {
        HStack(spacing: 12) {
          if showSkipper, skipperOnLeft {
            CommentSkipper(
              topVisibleCommentId: Bindable(session).topVisibleCommentId,
              previousScrollTarget: Bindable(session).previousScrollTarget,
              thread: thread,
              seenCommentIDs: session.seenCommentIDs,
              activeUsername: activeUsername,
              userScrollGeneration: session.userScrollGeneration,
              currentVisibleCommentID: { session.firstVisibleCommentID() },
              reader: proxy,
            )
          }
          if inlineActions {
            Spacer(minLength: 0)
          } else {
            ViewThatFits(in: .horizontal) {
              pill(showRatio: defSettings.showUpVoteRatio, compact: false)
              if defSettings.showUpVoteRatio {
                pill(showRatio: false, compact: false)
              }
              pill(showRatio: false, compact: true)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
          }
          if showSkipper, !skipperOnLeft {
            CommentSkipper(
              topVisibleCommentId: Bindable(session).topVisibleCommentId,
              previousScrollTarget: Bindable(session).previousScrollTarget,
              thread: thread,
              seenCommentIDs: session.seenCommentIDs,
              activeUsername: activeUsername,
              userScrollGeneration: session.userScrollGeneration,
              currentVisibleCommentID: { session.firstVisibleCommentID() },
              reader: proxy,
            )
          }
        }
      }
      .padding(.horizontal, 12)
      .padding(.bottom, 8)
    }
  }

  private func pill(showRatio: Bool, compact: Bool) -> some View {
    PostFloatingPill(post: post, showUpVoteRatio: showRatio, compact: compact)
      .fixedSize()
  }
}

@MainActor
@Observable
final class PostSession {
  var findingInComments = false
  var findQuery = ""
  var findFocusID: String?
  var findMatches: [String] = []
  var account: ScreenAccount?
  var sort: CommentSortOption
  let commentsLoad = CommentsLoad()
  var thread = CommentThread()
  private(set) var seenCommentIDs: Set<String>?
  var highlightID: ThingID?
  var hideElements = true
  var userScrollGeneration = 0
  @ObservationIgnored var topVisibleCommentId: String?
  @ObservationIgnored var previousScrollTarget: String?
  @ObservationIgnored private var shownRowIDs: [String: Int] = [:]
  @ObservationIgnored private var savedRowIDs: Set<String> = []
  @ObservationIgnored private(set) var scrolled = false
  @ObservationIgnored private var awaitsSuggestedSort: Bool

  init(account: ScreenAccount?, sort: CommentSortOption, awaitsSuggestedSort: Bool = false, hideElements: Bool = true, highlightID: ThingID? = nil) {
    self.account = account
    self.highlightID = highlightID
    self.sort = sort
    self.awaitsSuggestedSort = awaitsSuggestedSort
    self.hideElements = hideElements
  }

  private func suggestedSort(in data: PostData?) -> CommentSortOption? {
    guard awaitsSuggestedSort, let suggested = data?.suggestedSort, suggested != sort else { return nil }
    return suggested
  }

  func loadThread(
    commentID: ThingID?,
    data: () -> PostData?,
    isCurrent: () -> Bool,
    fetch: (_ sort: CommentSortOption, _ again: Bool) async -> Result<CommentThread, RequestFailure>,
  ) async -> Result<CommentThread, RequestFailure> {
    guard commentID == nil else { return await fetch(sort, false) }
    if let suggested = suggestedSort(in: data()) {
      sort = suggested
    }
    let first = await fetch(sort, false)
    guard case .success = first, isCurrent() else { return first }
    defer { awaitsSuggestedSort = false }
    guard let suggested = suggestedSort(in: data()) else { return first }
    let resorted = await fetch(suggested, true)
    guard case .success = resorted, isCurrent() else { return first }
    sort = suggested
    return resorted
  }

  func finishLoading(_ failure: RequestFailure? = nil, showsAtOnce: Bool) {
    commentsLoad.finish(failure)
    if showsAtOnce {
      hideElements = false
    }
  }

  func canRetryByItself(as credential: RedditCredential?, connectionReturns: Int? = nil) -> Bool {
    commentsLoad.failure?.isLostConnection == true && commentsLoad.returnsBefore < (connectionReturns ?? ConnectionWatch.shared.returns)
      && thread.comments.isEmpty && credential?.hasUsableToken == true
  }

  func snapshotSeenComments(_ stored: String?) {
    seenCommentIDs = stored.map { value in
      let tokens = value.utf8.split(separator: UInt8(ascii: ","))
      var ids = Set<String>(minimumCapacity: tokens.count)
      for token in tokens {
        if let id = String(validating: token, as: UTF8.self)?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty {
          ids.insert(id)
        }
      }
      return ids
    }
  }

  func selectSort(_ option: CommentSortOption, for postID: String) {
    sort = option
    awaitsSuggestedSort = false
    guard Defaults[.PostPageDefSettings].perPostSort else { return }
    Defaults[.PostPageDefSettings].postSorts[postID] = option
  }

  func rowShown(_ id: String) {
    shownRowIDs[id, default: 0] += 1
  }

  func rowHidden(_ id: String) {
    if let count = shownRowIDs[id], count > 1 {
      shownRowIDs[id] = count - 1
    } else {
      shownRowIDs[id] = nil
    }
  }

  func readerScrolled() {
    scrolled = true
    userScrollGeneration += 1
  }

  func saveScrollAnchor(atTop: Bool) {
    savedRowIDs = atTop ? [] : Set(shownRowIDs.keys)
  }

  func scrollAnchorRowID() -> String? {
    guard !savedRowIDs.isEmpty else { return nil }
    return CommentTree.rows(for: thread).first { savedRowIDs.contains($0.id) }?.id
  }

  func firstVisibleCommentID() -> String? {
    guard !shownRowIDs.isEmpty else { return nil }
    return CommentJumpNavigator.orderedCommentIDs(in: thread).first { shownRowIDs[$0] != nil }
  }
}

@MainActor
@Observable
final class CommentsLoad {
  private(set) var started = false
  private(set) var loaded = false
  private(set) var failure: RequestFailure?
  @ObservationIgnored var returnsBefore = 0
  @ObservationIgnored private var generation = 0

  func begin(connectionReturns: Int? = nil) -> Int {
    started = true
    returnsBefore = connectionReturns ?? ConnectionWatch.shared.returns
    if failure != nil {
      loaded = false
    }
    failure = nil
    generation += 1
    return generation
  }

  func isCurrent(_ request: Int) -> Bool {
    request == generation
  }

  func finish(_ failure: RequestFailure? = nil) {
    self.failure = failure
    loaded = true
  }
}

private struct Toolbar: ToolbarContent {
  @Environment(\.nav) private var nav
  var hideElements: Bool
  var subreddit: Subreddit
  @Binding var sort: CommentSortOption
  var place: NavPlace
  var findInComments: () -> Void
  var setCollapsed: (Bool) -> Void
  @Default(.CommentsSectionDefSettings) private var settings

  var body: some ToolbarContent {
    if ScreenAction.showsInNavigationBar {
      items
    }
  }

  @ToolbarContentBuilder
  private var items: some ToolbarContent {
    ToolbarItem(id: "postview-sort", placement: .topBarTrailing) {
      Menu {
        if !hideElements {
          Picker("Sort comments", selection: $sort) {
            ForEach(CommentSortOption.allCases) { opt in
              Label(opt.rawVal.value.capitalized, systemImage: opt.rawVal.icon)
                .tag(opt)
            }
          }
          Section {
            if settings.commentSkipper {
              Picker("Jump to", selection: $settings.commentSkipperMode) {
                ForEach(CommentSkipperMode.allCases) { mode in
                  Text(mode.label).tag(mode)
                }
              }
              .pickerStyle(.menu)
            }
            Button("Collapse threads", systemImage: "arrow.down.right.and.arrow.up.left") { setCollapsed(true) }
            Button("Expand threads", systemImage: "arrow.up.left.and.arrow.down.right") { setCollapsed(false) }
            Button("Find in Comments", systemImage: "text.magnifyingglass", action: findInComments)
          }
        }
      } label: {
        Label("Sort", systemImage: sort.rawVal.icon)
      }
      .animation(nil, value: sort)
    }

    if let community = subreddit.feed.community, !(place.column == .post && nav.activeRouter.feedColumnShowsBeside(subredditNamed: community)) {
      SubredditInfoToolbarItem(subreddit: subreddit, community: community, place: place)
    }
  }
}
