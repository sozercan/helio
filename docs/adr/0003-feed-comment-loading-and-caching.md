# ADR-0003: Feed, Comment Loading, Account Lists, and Caching

Status: Accepted

## Context

Helio renders long-lived, multi-account Reddit feeds, nested comment trees, and subscription/multireddit sidebars across iPhone, iPad, Mac Catalyst, and foldable iPhone Duo layouts. These surfaces must remain responsive while scrolling, survive runtime window resizes and layout switches without losing state, isolate multi-account mutations and fetches, and cope with Reddit API quirks, CloudKit duplicate rows, and SwiftUI/UIKit platform bugs.

This ADR captures the architectural invariants governing feed pagination, account-list persistence, comment loading and collapse state, caching, search, and adaptive multi-column layout.

## Decisions

### 1. Feed Pagination, Request Lifecycle, and Scroll Continuity

Implemented in `Sources/HelioKit/components/RedditListingFeed/FeedItemsManager.swift` and `Sources/HelioKit/components/RedditListingFeed/RedditListingFeed.swift`.

- **Immutable pagination query snapshots**: `Request` captures query parameters immutably for an entire pagination chain, including pages skipped as already read. Subsequent page fetches reuse the original `listQuery` rather than mutated feed settings because Reddit's pagination cursor belongs to the displayed query; each new chain adopts the current page limit.
- **Synchronous fetch reservation and main-actor coalescing**: `elementAppeared` runs on the main actor and `startFetch` reserves a `Fetch` containing the task, load kind and identifier synchronously before awaiting so rows appearing in the same frame coalesce into one page fetch. Each async entry point checks for cancellation before starting because a refresh can cancel a row task before it begins executing. Initial feed loads start in an unstructured `Task` inside `onAppear` so navigation transitions do not cancel the manager's fetch.
- **Superseding, cancellation, and account isolation**:
  - `current?.id == requestID` guards reservation cleanup so a superseded task never clears a newer request's reservation.
  - Because Swift task cancellation is cooperative and network callbacks can still return data or errors, request ID, cancellation, and account authorization are re-checked after awaiting `fetchFn`.
  - A fetch captured while signed out must fail rather than resolving whichever account is selected later.
- **Reload continuity and paging intent**:
  - A non-clearing refresh keeps `displayMode` at `.items` while `entities` are present so displayed rows stay mounted until replaced.
  - `loadMoreHeldBack` records paging intent during an in-flight reload because still-visible rows will not re-fire `onAppear` if the refresh returns the same posts.
- **A feed's source is part of its reload key** (`RedditListingFeed`, `UserView`): a profile's section is passed as `source`, and the fetch closure is built for that section. When it changes, `changeSource` drops the old section's request, items and cursor before the new one loads, so they can't end up under the new heading. A refresh asked for from outside the feed is a call on `FeedRefresher`, not a stored flag, because a flag that is already set can't ask again.
  - First-page and subsequent fetches deduplicate post IDs within a single page because Reddit occasionally repeats the same post in one response; the first copy is kept.
  - While the account is rate-limited, `FeedItemsManager` holds paging and reloads and schedules an automatic retry when the rate-limit window resets, rather than failing on every scroll. Holds before a fetch check the `oauth.reddit.com` budget, which feeds use; the retry after a failed fetch waits until the time in its `RequestFailure.rateLimited`, as a web-session feed may have fallen back to another host. A pending first-page reload in `.error(.reload)` (e.g. after a sort or filter change) must not be superseded by stale pagination even if the rate-limit window has just expired.
- **End-of-feed and hidden-read pagination**:
  - End-of-feed checks `after == nil || fetchedEntities.isEmpty` rather than comparing against page size: Reddit can return short pages and lossy listing decoding can skip individual children, so a nonempty page with a cursor remains pageable (while fetching without a cursor would restart from page 1).
  - `canLoadMore` includes `.onlyHiddenPosts` so Next Post navigation can continue past consecutive hidden-read pages, matching the feed's "keep looking" action.
- **Scroll performance and anchor preservation**:
  - `indexByID` mirrors `entities` for O(1) lookup as rows appear, avoiding quadratic scroll-time scans.
  - Appending fetched rows intentionally omits `withAnimation`, which causes scroll jumps and eagerly builds every new row in one frame.
  - Canvas rows trigger pagination without starting feed media prefetches, so only on-screen thumbnails load.
  - `shownRowIDs` is reference-counted rather than a `Set` because outgoing and incoming lists overlap and share the manager during layout transitions.
  - `scrollAnchorID` is recorded when scrolling stops rather than on row disappearance (covering the list hides rows in order and would record the last row as top). `onScrollPhaseChange` requires `oldPhase != .idle` so a newly built list starting idle at the top after a layout change does not overwrite the handed-over anchor before restoring it.
  - `replaceFetch` rebinds the manager's fetch closure to the new screen when a layout switch destroys the previous screen and the entry keeps its manager; `RedditListingFeed` retains the closure for this handoff.
- **Reddit ids**: `ThingID` holds the kind and the bare id, and is required to build a post, comment, message or user. Its `fullname` is what Reddit's API takes. `rowID` is what lists and saved data use: comments keep the kind appended (`abct1`) because collapsed comments are stored that way, posts use the bare id. An entity's identity never changes when its details load.

### 2. Settings, Subreddit Metadata, Flairs, and Video Cache

Implemented in `Sources/HelioKit/globals/Defaults/CachedDefaults.swift`, `Sources/HelioKit/globals/Defaults/UserCollectionsStore.swift`, `Sources/HelioKit/models/RedditEntities/Subreddit/Subreddit.swift`, `Sources/HelioKit/models/RedditEntities/Subreddit/SubredditData.swift`, `Sources/HelioKit/components/RedditListingFeed/RedditListingFeed.swift`, and `Sources/HelioKit/models/caches/caches.swift`.

- **In-memory `Defaults` caching and hoisting**: `Defaults[key]` decodes JSON on every read, which is expensive during lazy row construction on the main thread. `RedditListingFeed` hoists settings reads to the top of `body`, and `CachedDefaults` caches decoded values in memory until any user default changes. A lock-protected generation counter is checked before storing a decoded value so concurrent `UserDefaults` writes are never overwritten by stale decodes.
- **File-backed user collections with one-time `UserDefaults` migration**: Heavy user-owned collections (`filteredSubreddits` and `likedButNotSubbed`) live in `UserCollectionsStore` as atomic JSON files under Application Support (`Helio/UserCollections`) rather than `UserDefaults` (which bloats the app's plist) or CloudKit Core Data (which would alter the synced schema). `UserCollectionsStore` keeps the decoded arrays and an O(1) filtered-subreddit `Set` in memory behind a lock and `@Observable` backing properties so SwiftUI views and swipe actions never decode JSON per row. On first launch before the `UserCollectionsStore.migratedFromUserDefaults.v1` marker is set, any legacy values in `UserDefaults` (including `Defaults`'s `[String]` array-of-JSON-elements representation for `[Subreddit]`) are migrated idempotently to disk. Legacy keys are removed and the migration marker is written only after decoding and atomic file persistence succeed; undecodable legacy payloads are preserved untouched.
- **Feeds and settings keys**:
  - `Feed` says what a listing is: Home, For You, Popular, All, Saved, Discover, one subreddit (by name), or a combined feed (`a+b`, `r/mod`). What a feed can do (sorts, search, layouts, flairs, posting) follows from it. Subreddits compare by lowercased name, so a subreddit opened by name stays the same feed when its details load.
  - Per-subreddit settings are stored in `PerFeed` under `Feed.key` (`r/name`, or the built-in feed's keyword). The layout is one value per feed (`layouts`), replacing the compact flags and the separate canvas list.
  - Combined feeds keep the default sort. Turning off either sort preference stops reading and writing overrides while keeping previous choices for when the reader turns it back on.
  - Older versions and backups used a mix of names, `t5_` ids and bare ids. Names are converted when decoded. `t5_` keys are converted at launch and after a backup import from the cached subreddits, and the rest stay stored until a post or subreddit with that id loads. A key that could be a name or a bare id is kept as both.
- **Subreddit detail merging and coalescing**:
  - `SubredditData.takingAccountState(from:)` copies only `favorited` and `subscribed` from the cached sidebar copy because other cached fields are placeholders (no description, public type).
  - `loadIfNeeded` coalesces `/api/info` lookups and recent results through `RedditInfoLoader`, whereas `refreshSubreddit` bypasses the cache to query Reddit directly.
- **Flair fetching, caching, and picker stability**:
  - `flairsFetched` deduplicates flair API requests per session (flairs rarely change) and skips virtual feeds (Home, Popular, etc.) that have no Reddit flair endpoints.
  - Flairs observed on feed posts are cached in a single background Core Data save per page to keep the main queue free during layout.
  - Flairs seen on posts are saved as pickable, since people filter by them. Only Reddit's own flair list marks one as moderator-only, which hides it. Rows saved as `modFlair` by older versions mixed both and count as pickable until that list loads.
  - Searching inside a feed starts from the default search sort and never changes the feed's own sort. Filtering by flair alone also goes through Reddit's search, so it uses the search sort closest to the feed's. Text and flair narrow each other (`flair:"X" AND (text)`).
  - The flair picker stays visible whenever `selectedFilter != nil` so users can clear an active filter even if a refresh dropped that flair. Options are tagged by text (not the volatile colors that can change on background refresh and uncheck the active filter; flairs with identical text in different colors appear once).
- **Streamable cache**: `Caches.streamable` uses `ExpiringCache` backed by `NSCache` (with count limit and per-entry expiration) instead of a manual dictionary cache, so memory pressure evicts entries automatically without owning video players (`VideoPlayerHolder` owns `AVPlayer` lifetimes per ADR-0004).
- **Where a post is measured** (`PostSurface`): sizes depend on the column's width, the window's height and whether the post is a row or a crosspost's original. Building or measuring a post needs a surface. Only a feed that hasn't appeared yet and lists of link cards, which have no media, start from the window's size.
  - `FeedItemsManager` passes the feed's current surface in `FetchContext` and lays fetched posts out again if it changed while the request was in flight.
  - The row's sizes are still kept on the shared `Post`, next to the surface they were measured for; the post page keeps its own (`pageLayout`). Refreshing an open post measures it again for its row's surface, not the page's.

### 3. Account Lists, Subscriptions, Multis, and Core Data Concurrency

Implemented in `Sources/HelioKit/Persistence.swift`, `Sources/HelioKit/models/AccountLists/AccountListPersistence.swift`, `Sources/HelioKit/models/RedditEntities/Subreddit/Subreddit.swift`, and `Sources/HelioKit/views/Subreddits/SubItem.swift`.

- **Persistent store load error recovery**: `PersistenceController` loads stores synchronously (`shouldAddStoreAsynchronously = false`) and never calls `fatalError()` on store load failure. If opening the on-disk SQLite store fails with a verified corruption error (`NSFileReadCorruptFileError` or `NSSQLiteErrorDomain` codes `11`, `24`, or `26`, including wrapped underlying/detailed errors), `PersistenceController` logs via `os.Logger`, detaches any partially loaded stores, deletes the corrupted local store file and its SQLite sidecars (`-wal`, `-shm`, `-journal`), and retries once to recreate a clean local store (CloudKit and Reddit sync repopulate cached account data). For non-corruption errors (such as schema/migration errors, insufficient disk space, or permissions/path failures), `PersistenceController` preserves all existing store files untouched and falls back cleanly to an `NSInMemoryStoreType` store (`cloudKitContainerOptions = nil`), recording `storeLoadStatus` and `lastLoadError` so the app remains usable without losing local data. The in-memory fallback does not support batch deletes: Core Data raises an exception Swift cannot catch, so every bulk delete goes through `deleteEntities`, which deletes objects one by one there.

- **History lookups** use non-unique fetch indexes on `SeenPost.postID` and `CollapsedComment.commentID` so a page read or a single save need not scan the entire history. Core Data excludes fetch indexes from entity version hashes. Helio 3 changes the hash modifiers on just those two entities to trigger lightweight migration for existing stores. Duplicate IDs remain valid.

- **Serialized bulk reconciliation and isolated local writers**:
  - All subscription and multireddit bulk snapshots share one private Core Data queue (`Persistence.swift`) for reads, reconciliations, and saves so parallel network fetches cannot concurrently reconcile the same missing row.
  - Local transactions queue behind bulk reconciliation (not only their save) and execute in an isolated writer context so unrelated pending edits in a shared or injected context are untouched.
  - `LocalWriteResult` is `@unchecked Sendable` safely because its save `Notification` is passed only to Core Data's cross-context merge API.
- **Grant ownership and lock discipline**:
  - Account selection is not ownership: a still-installed credential grant may finish syncing even after another account becomes selected.
  - Only the final validation/save step acquires the credential owner's lease (serializing grant invalidation). The `stateRevisions` lock covers only lightweight revision bookkeeping and never disk or network work; UI-owned `authorizationIsInstalled` checks must not wait on a lease held by a background disk save.
- **Optimistic mutation serialization, account capture, and conditional rollback**:
  - Subscription and favorite gestures share a single `MutationKey` reservation because an optimistic value is not a confirmed baseline and unsubscribing can delete a row that a pending favorite would roll back.
  - Favorite network calls invoke `doRequest` directly with `persistence.credential` rather than the selection-resolving wrapper so a mid-flight account switch cannot mutate the wrong account. Subscription mutations re-persist the server-acknowledged state even after an optimistic write.
  - `setSubscription` writes the requested explicit state rather than toggling row existence—multireddits can cache unsubscribed subreddits—and preserves newer local metadata such as a newer favorite.
  - Optimistic writes capture the persisted favorite state and revision atomically inside the transaction rather than from a potentially stale view model. On failure, subscription rollback restores the confirmed favorite even if a multi recreated the deleted row with defaults, without overwriting a newer local write; favorite rollback only updates existing rows matching the expected state so it never clobbers a newer toggle or recreates an unsubscribed row.
- **Favorites**: Reddit only keeps favorites for subreddits you've joined, so the star on any other subreddit is saved on this device in `likedButNotSubbed`, shared by all accounts. `AccountListPersistence.toggleFavorite` picks the store from the saved `Membership`, and the Favorites section lists both. Removing a favorite never changes the subscription. A device star kept from before joining still counts and is the first thing removed.
- **Reddit API and CloudKit reconciliation invariants**:
  - Followed profiles (`u_name`) come back from the subscriptions endpoint and are saved like any other row, because the subscribe button decides from the saved row whether to follow or unfollow. The subreddit list, Spotlight and Home Screen shortcuts leave them out through `CachedSub.joinedCommunities`, which also leaves out multireddit members you haven't joined.
  - Membership in Reddit's subscriptions endpoint is authoritative even when `user_is_subscriber` is omitted from an entry.
  - Pre-mutation sync responses must not recreate rows deleted by an optimistic unsubscribe, and multi members recreated after local deletion must not regain stale subscriber or favorite flags.
  - Removing a multi or member triggers orphan cleanup for non-subscribed rows previously retained by subscription sync.
  - CloudKit can deliver duplicate rows; sync deduplicates to one row per Reddit fullname without affecting other accounts' rows.

### 4. Comment Trees, Collapse State, Actions, and Theming

Implemented in `Sources/HelioKit/models/RedditEntities/Comment.swift`, `Sources/HelioKit/models/RedditEntities/CommentThread.swift`, `Sources/HelioKit/views/PostView/CommentTree.swift`, `Sources/HelioKit/components/Links/CommentLink/CommentLinkContent.swift`, `Sources/HelioKit/components/Links/CommentLink/CommentLinkFull.swift`, `Sources/HelioKit/models/HelioTheme/CommentsTheme.swift`.

- **One owner per thread** (`CommentThread`): a post page holds one thread, which keeps each comment's replies by the parent's `ThingID` and is replaced as a whole on refresh. Replies, deletions and loaded replies change it through `insert`, `removeLeaf` and `load`. Comments and the post only point back to it weakly, so a replaced thread is released.
  - Deleting a comment removes its row, or turns it into a `[deleted]` one if it has replies, as Reddit does. Outside a thread (profiles) the row reads `[deleted]` until the list reloads.
  - A reply to the post shows on top of every open page of that post, without a request. A comment that is already in the thread isn't added twice, for example when "load more" returns your own new reply.
- **Rows that aren't comments** (`CommentNode`): "load more" and "continue thread" have their own types and never become a `Comment`, so their ids can't be saved as seen, voted on or counted as comments. Reddit's JSON tells them apart by `children`, which only "more" items have.
  - Every "continue thread" item has the id `_`, so its row is keyed by its parent (`"abct1-continue"`). Tapping it opens the thread highlighted at that parent. "Load more" rows are keyed `"abcmore"`, which is also the `id` sent to `morechildren`.
- **Collapse** (`Comment.isCollapsed`): what the reader chose (`userCollapse`) wins over the default. The default is collapsed for comments Reddit collapses (low score, crowd control), for a top-level AutoModerator comment if the setting is on, and for users blocked in the app.
  - Only the reader's own taps are saved, and only when they differ from the default. Collapsing all threads and Find in Comments change the open page only.
  - `CollapsedComment` rows are keyed by the row ID (`"abct1"`). `expanded` marks a comment the reader opened. Rows from before it existed mean collapsed. Some of those were saved by the AutoModerator setting and look the same as the reader's own, so they stay collapsed; one tap opens them for good.
- **Comment actions and SwiftUI workarounds**: `CommentSwipe.selectText` is filtered out of `swipeActions` because an explicit Select Text button already opens the selection sheet. Context-menu sharing uses imperative `ShareUtils.shareItem` presentation instead of `ShareLink`, which breaks inside SwiftUI `.contextMenu`.
- **Contrast and indent-guide theming**:
  - OP author names use `badge.subColor()` (the theme accent) rather than the global app tint so the High Contrast theme reaches a 7:1 contrast ratio.
  - When `indentColors` is non-empty, reply guides switch from curved `indentColor` lines to straight depth-cycled bars, `indentCurve` becomes the indent step, and `indentColor` is repurposed to draw separators between comments.

### 5. Search, Adaptive Multi-Column Layout, and Platform Chrome

Implemented in `Sources/HelioKit/views/Search.swift`, `Sources/HelioKit/models/SearchHistory.swift`, `Sources/HelioKit/views/Subreddits/Subreddits.swift`, `Sources/HelioKit/views/Subreddits/SubredditsStack.swift`, `Sources/HelioKit/components/RedditListingFeed/RedditListingFeed.swift`.

- **Search placement, coalescing, focus, and history**:
  - `Search` uses `.searchable(..., placement: .navigationBarDrawer(displayMode: .always))` because toolbar placement hid the field on iPhone inside the tab view. `RedditListingFeed` also specifies `.navigationBarDrawer` to work around an iOS 26+ split-view toolbar bug where dismissing search immediately re-focuses it.
  - Global search treats the text and category as one query. Typing debounces for 250 ms. Selecting history or submitting starts immediately and coalesces the corresponding edit. Each authorization gets its own search instance. Changing queries discards outstanding work and uses the same filtering, retry and late-response checks as feeds.
  - Category searches page through Reddit cursors, with a manual load action for short or fully filtered pages. A sort or time change restarts post results. `SearchSort` is separate from the feed sorts. It is still saved in their shape (Best is Relevance, Controversial is Relevance with a time range), so older preferences and backups load. Post results always use the default layout.
  - Recently Read matches all query terms against title, author and community locally. Temporary keyword filters store an absolute expiry, separate from permanent keywords. Each new filter snapshot ignores expired mutes. Already filtered pages stay stable until reloaded.
  - The comment jump button follows visible replies in reading order, using Reddit’s submitter flag for the original poster. Bulk collapse and expand affect loaded root threads in this view only, preserving individually saved collapse preferences.
  - Opening the Search tab focuses the field only when empty; the Search quick action always focuses it.
  - Favorite searches in `SearchHistory` are exempt from the `maxRecents` pruning cap.
- **Three-mode Posts tab and layout state handoff**:
  - `SubredditsStack` adapts between a 3-column `NavigationSplitView` on wide windows, a collapsed single stack on narrow windows (overriding `horizontalSizeClass` to `.compact` on narrow regular-width iPad/Mac windows), and a custom two-pane layout (`usesPanes`) on open iPhone Duo.
  - `SubredditsStack` tracks its measured `frame` rather than screen size. `chooseLaunchFeed` waits until `layout.measured` is true so narrow regular-width windows aren't misclassified, falling back to Home when columns show to avoid an empty feed column while preserving any feed already chosen (e.g. by a quick action).
  - Feeds, comments and web history survive a layout switch because their models live in the [navigation entry](0001-navigation-and-adaptive-layout.md), not in the view.
  - `subsList` sets `.environment(\.navPlace, .posts(.feed))` so saved posts opened from the sidebar replace the open post in the detail column. The detail post is keyed with `.id(post.route)` (two highlighted comments from one post are distinct threads) and its empty placeholder uses `selectedTheme.posts.bg` so the column does not change shade when a post opens.
- **Open iPhone Duo hinge layout**:
  - A vertical hinge inside the window puts the feed and post in separate panes by default. In landscape the feed menu offers Single View, which uses the same navigation stack as a narrow window across the full width. The preference is stored separately from the divider position so switching back restores the split.
  - The two-pane layout bypasses both `NavigationSplitView` (neither half meets `minPostWidth`, causing the feed to overlay the post) and `ArrangementView` (which splits space left of the side tab bar in half, letting the post pane cross the hinge).
  - Each pane ignores safe-area insets only on its hinge edge: the feed stack would otherwise inherit the side tab bar's inset twice, while the post pane keeps the tab bar inset so content does not run underneath it.
  - Canvas grids compute around the window's `WindowMetrics.divisionFrame` so tiles do not straddle the hinge.
- **Sidebar selection and platform chrome**:
  - `RowSelection` pairs `dest` with `inFavorites` (favorited subreddits appear twice) and compares feeds, so subreddits opened by name highlight their row. When a favorite row disappears (unstarred or hidden by search) or a feed opens externally, selection resolves to the non-Favorites row. `selectedRow` is hoisted once at the top of `body` to avoid scanning subreddits per row.
  - `sidebarSelection` blocks clearing selection beside the feed (preventing Mac Command-click from emptying the feed column) while allowing Back to clear it in a stack. `searchFocused` (`@FocusState`) is separate from `searchPresented` so Find can refocus an already-presented search field after keyboard dismissal.
  - `themedListSection` is disabled in the sidebar so system selection highlights work. iPad keeps system sidebar material; Mac Catalyst uses the theme list background with a 1pt hairline divider so the window below the toolbar is one shade.
  - The alphabetical section index uses SwiftUI's native `.sectionIndexLabel` and is hidden on Mac Catalyst via `.listSectionIndexVisibility(.hidden)`.
  - On Mac Catalyst: navigation titles are forced `.inline` (large titles draw a mismatched band under `MacTabToolbar`), `.sidebarToggle` is removed from the nav toolbar (owned by `MacTabToolbar`), the root post column hides its navigation bar (pushed screens keep theirs, and root web pages omit the iOS/iPadOS Close button), subs search and Edit live in a custom `safeAreaBar` (preventing floating Mac nav bar bleed-through), and `.focusEffectDisabled()` suppresses a duplicate focus ring inside the custom search capsule.
- **What the reader did to a post or comment** (`models/RedditEntities/ThingMarks.swift`, `models/HiddenContent.swift`):
  - `ThingMarks` owns votes, saves, hides and reads by `ThingID`. Data from Reddit passes through `reconciled` before it becomes a `Post` or `Comment`, and a change reaches every live copy shown to the same account. Both constructors need an account, so no list can leave this out.
  - Votes and saves are kept for five minutes, because Reddit can serve the older state for a while and a refresh can land while the request is in flight. Each keeps its last confirmed change and its pending ones in order. Pending ones always apply, and a confirmed one retires older pending ones. A removed vote (`likes == nil`) is a vote like any other. A rejected change falls back to the newest pending one, then the confirmed one, then what was there before.
  - Hides last until the app quits and count only after Reddit accepts them.
  - Votes, saves and hides belong to one sign-in (`AuthorizationID`) and are dropped when the account is removed.
  - Reads belong to the device: `SeenPost` rows never named an account, and giving old rows to one would hide or lose them for the others. The Recently Read history is per account. Lists load the rows of a whole page in one fetch (`loadReads`), never per row, and a read changed in this session wins over a stored one. Writes store the newest state when they run, so their order doesn't matter.
  - Marking a post read without opening it stores its current comment count, so only later comments count as new. Rows saved by older versions with a count of 0 stay as they are until the post is opened.
  - A post opened before its details load is marked read once they arrive, because the count and the history entry need them.
  - Copies made on a background thread join on the main thread after they are built, then pick up what they missed.
  - Users blocked in the app are saved per account in `Defaults[.blockedAuthors]` and dropped when the account is removed. Feeds and post search hide their posts, and their comments start collapsed (like AutoModerator's) so the thread under them stays reachable. That collapse isn't saved, because blocks are per account and can be undone. Blocks made elsewhere aren't fetched, which avoids an extra request at launch; Reddit already leaves most of those out of listings.
- **Comment page details**:
  - Collapsing a comment whose header scrolled off screen scrolls the least amount needed to bring the header back (`CommentRevealer`). It is a class so the environment value stays stable and rows aren't invalidated when the post view redraws. Automatic collapses (AutoModerator, blocked users) don't scroll.
  - The comments request starts when navigation opens the post (`Router.onOpen` → `PostCommentsPrefetch`), not in `PostView.onAppear`: building the post page holds the main thread for a few hundred milliseconds, and `onAppear` only runs after it. The prefetch runs in a detached task so it doesn't wait for the main actor either. The request is pinned to the account selected when the post opened, so a quick account switch can't file another account's answer under it, and nothing is prefetched when no signed-in account is selected. The page's first load takes the response if its account authorization (`AuthorizationID`), post, linked comment and sort match; otherwise it sends its own request. A response no page takes within 10 seconds is dropped and its request cancelled. Pull-to-refresh, sort changes and retries never use it. Reselecting a post already in the router's path sends nothing, as its page stays and has already loaded.
  - Once the reader has scrolled the post page, a late comment load doesn't jump back to the linked comment.
  - "Load more" stubs pass the page's comment sort, and Reddit's "continue this thread" stubs (count 0 with child ids) still load.
  - Reply drafts are saved under the parent's fullname and edit drafts under `edit:` plus the comment's fullname, so an unsent reply and an unsent edit of one comment never load into each other. A draft left empty or unchanged is deleted on close.
- **Settings and swipe actions**: "Reset preferences" resets only the keys in `Defaults.Keys.resettablePreferences` and keeps everything the user made (accounts, custom themes, tags, search history, favorites, filtered communities, blocks, drafts). A saved swipe action only picks which action fills a slot; its icon and color come from the current app version, so changed icons reach existing setups. The Haptic feedback setting gates every vibration through `Hap.enabled` and `appSensoryFeedback`.

## Consequences

- Feed scrolling, paging, and layout switches avoid duplicate API calls, scroll jumps, quadratic row lookups, and lost scroll/comment state, at the cost of explicit coordination between `FeedItemsManager` and the navigation entry that keeps it.
- Account-list persistence guarantees multi-account isolation and rollback safety against concurrent syncs and CloudKit duplicates, requiring all bulk and local mutations to route through the shared private queue and `MutationKey` reservation.
- Platform-specific layout and SwiftUI workarounds (iPhone Duo hinge panes, iOS 26+ search placement, Mac Catalyst toolbar chrome, `ShareLink` context-menu bypass) are centralized in their respective views and must be re-verified when minimum OS targets or SwiftUI behaviors change.

### Draft ownership, cache cleanup and backups

- Clear Cache deletes only the three replaceable Core Data caches (`CachedSub`, `CachedMulti`, `CachedFilter`). Read markers, collapsed threads and drafts have separate lifetimes. New entities are preserved by default.
- A composer keeps the account of the screen it was opened from (`ScreenAccount`, ADR-0002) and sends only as that account. Existing draft lookup fields include the credential ID and normalized account name, then the destination. Until a name is available, the draft is scoped to the authorization fingerprint and can be found again when the name arrives. Older drafts have no owner, so opening a composer never restores one automatically. An explicit recovery prompt lets the reader assign one to the current account without a schema migration.
- A post draft is one `PostDraft` record, read and written as a `PostForm`. The kind of post and its toggles used to sit beside it in `postDraftOptions`; opening the composer moves them into the record. Model changes go in a new version of `Helio.xcdatamodeld`, never into an old one, so Core Data can migrate the stores people already have.
- Settings backups contain portable preferences, themes, local favorites and community filters. The versioned JSON envelope excludes sessions, account selection, drafts and histories. Flat legacy files use the same allowlist and validation. Restore preserves the destination's credential sync preference and validates the entire input before applying collections and preferences.
