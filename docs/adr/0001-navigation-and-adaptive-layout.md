# ADR-0001: Navigation, Command Routing, and Adaptive Layout

Status: Accepted

## Context

Helio runs across iPhone, iPad, iPhone Duo (folded and unfolded postures), and Mac Catalyst. Its navigation stack, toolbar/menu commands, web link presentation, and window geometry must adapt continuously at runtime as windows resize, split views collapse or expand, and foldable devices change posture—without losing navigation state, leaking credentials, or running afoul of UIKit/SwiftUI/Mac Catalyst platform quirks.

## Decisions

### 1. Adaptive Window Metrics & Foldable (iPhone Duo) Layout

- **Window-driven layout over device idiom** (`Sources/HelioKit/globals/WindowMetrics.swift`): Layout decisions read `WindowMetrics.isWide` (regular horizontal size class) rather than `userInterfaceIdiom` or `UIScreen.main.bounds`, because device idiom cannot distinguish an unfolded iPhone Duo or a narrow iPad split window. Until the first layout pass delivers the horizontal size class, startup falls back to estimating `isWide` from `width >= 700`.
- **Thread-safe observation** (`Sources/HelioKit/globals/WindowMetrics.swift`): Background work (post setup, image processing) reads metrics while the main thread updates them. Metrics are stored as `@ObservationIgnored` properties guarded by `NSLock` with manual `Observation` access/mutation notifications.
- **iPhone Duo safe-area and hinge geometry** (`Sources/HelioKit/globals/WindowMetrics.swift`):
  - `ignoresSafeArea` does not reach every inset on a folded iPhone Duo (specifically the status column), so `WindowMetricsReader` manually adds `safeAreaInsets` back.
  - `contentFrame` (in global coordinates) defines the safe-area content region so columns extending under the Duo's side tab bar can intersect with it to compute actual usable width.
  - `divisionFrame` (in global coordinates) marks the open iPhone Duo's hinge so content and controls do not span it (`nil` on displays without a hinge). It is retained across all postures—including flat—so layout does not jump when posture changes.
  - Only a window the hinge runs through splits into feed and post panes (`SplitLayout`). Because the division is read with `.includeInactive`, a window on one screen of an open Duo (two windows side by side) still sees the hinge at its edge; it gets the one-stack or split-view layout its own width calls for.
  - On an open Duo, UIKit gives every navigation bar in the tab view the floating side tab bar's trailing inset (84pt), including the feed pane's bar, which sits nowhere near it. Neither SwiftUI's `ignoresSafeArea` nor UIKit's `additionalSafeAreaInsets` removes it, so the system search field there stops short of the pane's edge. `paneSearchable` (`Sources/HelioKit/components/PaneSearchable.swift`) drops `.searchable` when the pane's trailing edge is the hinge, and the feed, subreddit and Settings lists put a full-width field (`PaneSearchRow`) in their first row instead; everywhere else keeps `.searchable`. The field is a row, not a top `safeAreaBar`, so it scrolls away like the system search drawer: a pinned bar under a large title stayed on screen and made the list bounce at the top, because the title's collapse moved the bar and changed the list's top inset while scrolling.
  - Reading `reservedRegions(kind: .division)` is guarded with `#if compiler(>=6.4)` because the API exists only in the iOS 27.1 SDK (Xcode 27.2) and is invisible to Xcode 26.

### 2. Single-Stack / Split-View Navigation Model

- **Lossless single-stack partitioning** (`Sources/HelioKit/Navigation/Router.swift`): The posts tab's navigation state is stored as a single stack—ordered as collapsed split view displays it (the feed and screens opened from it, followed by the first post and screens opened from that)—and partitioned into feed and post columns when shown side by side. This keeps collapsing and expanding lossless.
- **Column-aware routing** (`Sources/HelioKit/Navigation/Nav.swift`, `Sources/HelioKit/Navigation/Router.swift`): Callers pass their `navColumn` environment value when opening destinations. From the posts split view's feed column, opening a post replaces the post column's screens, while any other destination stacks onto the feed column without disturbing the open post. From the post column or outside the split view, destinations push onto the top of the whole path.
  - On Catalyst a pushed feed can fall back to the window width even when its stack measures the column correctly. Both split-view columns supply the column identity and measure the pushed feed at the destination so titles and images fit as the window changes size.
  - An incoming link to a feed already visible in Posts leaves that feed and any post beside it in place. When another tab is active, a link back to the root feed reuses the root and closes the screens above it.
- **Sidebar selection & root protection** (`Sources/HelioKit/Navigation/Router.swift`):
  - Selecting a different feed in the sidebar replaces the entire detail path so screens from the previous feed do not stay stacked on the new one.
  - While the sidebar is shown beside the detail column, the path's root feed cannot be popped by Back (which would blank the detail column). However, a post or user opened as the first screen (e.g., from a link) can always be closed. When collapsed into one stack, the feed pops normally back to the subs list.
  - On an open iPhone Duo, `feedPanePath` holds the feed and screens opened from it on top of the subs list; emptying it (returning to the subs list) also clears `postColumn` so an orphaned post is not left open.
  - `Router.showsPostBesideFeed` tracks when the post column is visible alongside the feed (split-view columns or open iPhone Duo's two panes), governing active-post highlighting and Next/Previous Post behavior.
- **Subreddit identity & in-place detail merging** (`Sources/HelioKit/Navigation/Router.swift`):
  - Feeds are matched with `==` on `Subreddit.feed`. `Feed` keeps the built-in feeds apart from subreddits, so `r/home` is never Home, and compares subreddit names without regard to case.
  - Re-selecting the same feed preserves its navigation stack and merges updated subreddit details in place (taking only account state via `takingAccountState` when details are already present). Updating in place keeps the feed view, and loaded posts referencing the subreddit bound to a single instance without dropping loaded pages.
- **Programmatic tab switch echo suppression** (`Sources/HelioKit/Navigation/Nav.swift`): SwiftUI's `TabView` can echo a programmatic tab change back as a same-tab tap, which would reset the target tab's stack. Echoes are ignored only until the next main-actor turn so subsequent real same-tab taps still reset the tab.
- **In-app web pages & Markdown link routing** (`Sources/HelioKit/Navigation/Nav.swift`, `Sources/HelioKit/Navigation/Router.swift`, `Sources/HelioKit/Navigation/injectInTabDestinations.swift`):
  - In the posts tab, Reddit links (posts, subreddits, users) and in-app web pages open from the originating column; other links or tabs fall back to app-level URL handling. Markdown links are intercepted via `ColumnLinkOpener` because app-level URL handling lacks `navColumn` context.
  - **Use default browser** is off by default. When enabled, Helio sends outgoing web links to the system after checking for native Reddit destinations. This lets the browser use its own sign-ins without sharing cookies with Helio. The system can open universal links in their associated apps. Incoming links from Helio Everywhere, including unresolved share links, keep their in-app fallback to prevent a redirect loop.
  - Markdown wraps website links in `helioapp://`. The browser handoff restores HTTPS and leaves image links to the viewer. For Reddit web pages, a fragment directive (`:~:open-in-browser`) tells Helio Everywhere to skip its automatic redirect. It preserves the page anchor and stays out of the HTTP request.
  - Safari can report a second navigation without the fragment after the first page commits and before it finishes loading. Helio Everywhere remembers the requested page until the tab closes or its main frame navigates elsewhere. A completion or error clears the handoff only if it matches the current page in that tab. The comparison includes the query and ignores the fragment, subreddit capitalization, a trailing slash, and the `www.` prefix.
  - For in-app browsing, `WebPageScreen` (`.web(URL)`) handles Mac Catalyst, split views beside the feed, content warnings and pages with enabled web extensions. Other pages use Safari's sheet.
  - `WebPageScreen` intentionally bypasses `readableWidth()` so web pages lay out across the full column width.
- **Full-width back-swipe gesture** (`Sources/HelioKit/Navigation/Router.swift`): `"Swipe anywhere to go back"` (`swipeAnywhereEnabled`) uses iOS 26's `interactiveContentPopGestureRecognizer` while leaving the standard edge `interactivePopGestureRecognizer` untouched. It defaults to `false` because full-width back swipe competes with horizontal post/comment swipe actions, which are disabled while it is on.
- **Row swipes yield to the edge back swipe** (`Sources/HelioKit/Navigation/BackSwipe.swift`, `Sources/HelioKit/extensions/ViewModifiers/swipers/SwipeActions.swift`): a post, comment or message swipe that starts while any navigation controller's pop gesture is active never takes an offset, so a back swipe that also reaches a row can't fire its action (by default a right swipe downvotes). The check runs once per drag start and walks the window's view controllers instead of measuring distance from the edge, so swipes that start near the leading edge of a nested comment or a split-view column still work.

- **Settings navigation** (`Sources/HelioKit/views/Settings/Settings.swift`): A compact window shows the category list at the root of the stack. In a wide window the first destination is the sidebar selection and the rest of the same path drives the detail stack.
  - An empty path previews Appearance without pushing it, so folding returns to the directory or its search results. Opening a detail from the preview records Appearance as its parent.
  - Search includes former labels and opens the parent category before a nested destination, so Back works the same as browsing. The layouts share the search text but manage focus separately so resizing keeps the current screen open. A selected result stays in view across layout changes until the user scrolls away or leaves that screen. With full-width back swipe enabled, searching for a swipe action opens Gestures to explain why the action is disabled.
  - The window presents What’s New so rebuilding the Help screen on resize leaves the sheet open.

### 3. Command Target Routing, Menu Bar, Toolbar & Keyboard Shortcuts

- **Active target registration & lifetime** (`Sources/HelioKit/Navigation/CommandTargets.swift`):
  - Screens register while shown via `commandTarget(_:)`. In a single stack, commands follow the top screen; in the posts split view, they track both the feed column and the post column, with Refresh and Find targeting the screen shown last.
  - Screens pushed over a posts-tab column root do not know their column; fallback resolution maps `.post` to `.post` and everything else to `.feed`.
  - `CommandTargetLifetime` ties cleanup to a reference type's `deinit` stored in `@State`, so covered screens retain registration while discarded screens release it.
- **Collapsed-stack feed retention & cleanup** (`Sources/HelioKit/Navigation/CommandTargets.swift`):
  - `postsFeed` is retained after unregistering because in a collapsed stack an opened post covers its feed while Next/Previous Post still needs the feed's post list.
  - `forgetPostsFeed` clears `postsFeed` when a stack is discarded (e.g., on account switch) so old posts and captured credentials are not retained.
- **Adjacent post navigation & covered-feed pagination** (`Sources/HelioKit/Navigation/CommandTargets.swift`):
  - Beside the feed, Next/Previous Post moves from the post column's root post even under pushed screens (matching list selection behavior); in a single stack, it only works from the post itself, not from a profile or another post pushed over it.
  - `feedPostID` requires the feed column's top screen to be a post-listing feed so standalone posts (opened from the subs list or a link) do not navigate against a stale feed, and profiles pushed over a standalone post do not hijack it.
  - `CommandTargets.Target` exposes `canLoadMore`/`loadMore` because a feed covered by its post cannot trigger row-appear pagination. Next Post loops up to `maxPagesPerStep` pages because mixed listings like Saved can return pages containing only comments and zero posts.
- **Modal & UIKit presentation blocking** (`Sources/HelioKit/Navigation/CommandTargets.swift`, `Sources/HelioKit/Navigation/NavCommands.swift`):
  - `.modal` targets (such as a reply composer or full-screen media viewer) block commands from acting behind them or closing them by navigating.
  - `isCoveredObservably` intentionally excludes UIKit presentations (such as share sheets) when computing SwiftUI menu enabled state because UIKit dismissals do not trigger SwiftUI menu redraws and would leave items stuck disabled; commands check full `isCovered` (including `windowPresentsSomething()`) at execution time.
  - `windowPresentsSomething()` walks the entire `presentedViewController` chain (because a share sheet can sit on top of an active `UISearchController`) while excluding `UISearchController` itself so Find and Refresh keep working during active search.
- **Cross-platform `ScreenAction` & Mac toolbar stability** (`Sources/HelioKit/Navigation/ScreenAction.swift`):
  - Screens register actions with `CommandTargets`; `NavCommands` exposes them in the menu bar, Mac renders them in `MacTabToolbar` (`NSToolbar`) above the screen's column, and iPhone/iPad keep their SwiftUI navigation bar menus.
  - `ScreenAction.Entry` implements `Equatable` by visual presentation only, ignoring closure identity.
  - `toolbarEdit` computes a minimal middle-range diff preserving shared prefix/suffix items so tabs and the sidebar button are not rebuilt as screen actions come and go.
- **Flair filter & Account menu invariants** (`Sources/HelioKit/Navigation/ScreenAction.swift`, `Sources/HelioKit/Navigation/NavCommands.swift`):
  - Flairs are deduplicated by text (the cache can hold identical flair text in different colors), active selection matches by text (colors can change across refreshes), and the Flair section remains shown when `selected != nil` even if the list is empty so users can clear an active filter dropped by a refresh.
  - The Accounts menu is accessible from any tab (blocked while covered because Log Out's alert cannot present over a sheet). `NavCommands` observes `generalDefSettings` and passes the observed `selectedID` so the checkmark tracks switches made elsewhere. Resolution falls back to `manager.selectedCredential` if the stored ID was deleted, and switching checks for any valid credential different from `selected` (rather than `count > 1`) so users can switch away from a signed-out selected account when one other account exists.
- **Menu bar & keyboard shortcut platform quirks** (`Sources/HelioKit/Navigation/NavCommands.swift`, `Sources/HelioKit/Navigation/ScreenAction.swift`):
  - Every keyboard shortcut requires Command (and Option for arrows) so none hijack text-field input.
  - Screen-action menus always render as submenus (using disabled placeholder items when unavailable): switching between a submenu and a regular item reorders items on Mac, and submenus cannot be disabled directly on Mac.
  - Menu bar `Toggle` items are text-only: on Mac Catalyst, a menu bar `Toggle` with an icon never invokes its action.
  - Feed and post menus live in the single `CommandGroup(before: .toolbar)` because actions in a second group before toolbar items never fire on Mac.
  - Edit > Find is placed after `.pasteboard` instead of replacing `.textEditing`, because `.textEditing` never renders on iPad (which would also suppress its shortcut).
  - Reddit API state guards disable vote commands on archived posts and reply commands on archived or locked posts.

### 4. Home Screen Quick Actions

- **Slot budget & backwards compatibility** (`Sources/HelioKit/Navigation/QuickAction.swift`): iOS displays at most 4 Home Screen quick actions; Search and Saved take 2, fixing `maxSubreddits` at 2. Capitalized shortcut type strings from older app versions remain supported, and legacy `"subFav"` items (which stored placeholder `"sub"`) read `localizedTitle` until shortcuts are rebuilt.
- **Target resolution & focus** (`Sources/HelioKit/Navigation/QuickAction.swift`, `Sources/HelioKit/Navigation/Nav.swift`):
  - `cachedSubreddit` fetches the current account's `CachedSub` so an opened subreddit has its icon and account state.
  - `popToFeed` closes screens pushed on an already-selected feed so quick actions always land on the feed itself.
  - `searchFocusRequest` is a monotonic counter rather than a boolean so repeated Search quick actions re-focus the field even when the Search tab is already active.

### 5. Multiple Windows

- **Per-window state** (`Sources/HelioKit/Navigation/WindowState.swift`): Each `UIWindowScene` gets its own `WindowState` with its own `Nav`, `CommandTargets`, `WindowMetrics`, reply composer, Log Out confirmation and moderation alert. `WindowRoot` in `HelioScene` creates it and puts it in the environment, and views read these from the environment (`\.nav`, `\.commandTargets`, `\.windowMetrics`), not from app-wide singletons. Credentials, Core Data, caches, theme, Spotlight and inbox notifications stay app-wide on purpose.
- **App-wide work belongs to the app** (`Sources/HelioKit/models/System/AppCoordinator.swift`): startup work, refreshing the profile and inbox, following the selected account and Spotlight run once per app, not once per window. The coordinator also picks one host window for things the app shows once (onboarding, What's New). If that window closes or leaves the screen, another window takes over. Onboarding is a state of the app, not an entry in a window's sheet queue, so finishing it in one place finishes it everywhere.
- **Menu commands follow the key window** (`Sources/HelioKit/Navigation/NavCommands.swift`): Commands read the focused window's state through `focusedSceneValue(\.windowState)`, so shortcuts and menu items act on the window in front and are disabled when no window is open.
- **The active window, for code outside views**: App Intents, notification taps, Home Screen quick actions and the account switcher's default closures have no environment, so they use `WindowState.active`. It is the window most recently touched or made key. A window-level gesture recognizer that fails at once records touches without taking part in gesture handling. Before any window exists (a cold launch from an intent or a notification), `active` creates a pending state that the first window claims, so the navigation isn't lost.
- **Static size fallbacks**: `CGFloat.screenW`/`screenH`/`screenScale` read `WindowMetrics.current`, the active window's metrics, because many of their callers run off the main thread or outside views. Layout that differs between windows reads the window's metrics from the environment (`contentWidth`, `columnContentWidth`, split layout, hinge division, wide layout, media height). Post layout takes the window height as a parameter (`relayout`, `pageLayout`, `getPostDimensions`); a post built while fetching uses the active window's height, and the feed's relayout pass corrects it for its own window.
- **Actions that finish later stay in their window**: a share sheet presents from the window it was started in, swipe and context-menu actions pass their window’s composer directly to the command, and a Home Screen quick action waits for the scene session it arrived with.
- **Layout handoffs are per window** (`Sources/HelioKit/globals/ScreenStates.swift`): each layout scope keeps its own handoff, and a screen only takes over state handed off in its own scope, so two windows changing layout together (rotating an iPad with two windows) keep their own state and a web view never moves to another window.
- **Opening windows** (`WindowRoute`): "Open in New Window" on posts and subreddits calls `openWindow(value:)` with a small `Codable` route rather than a `Router.NavDest`, so scene restoration saves only ids. A post opens on its subreddit's feed with the post beside or on top of it. External URLs prefer an existing window (`handlesExternalEvents(preferring: ["*"])`) instead of creating one per link.

## Consequences

- **Consistent multi-form-factor behavior**: Window resizing, iPad multitasking, Mac Catalyst toolbars/menus, and iPhone Duo folding share one navigation model and metrics source without losing stack state or spanning hardware hinges.
- **Explicit platform workarounds**: Several invariants exist specifically to counter SwiftUI, UIKit, and Mac Catalyst bugs (menu reordering, icon-bearing toggles, `.textEditing` on iPad, `TabView` selection echoes, `ignoresSafeArea` on Duo). Removing or simplifying them requires re-verifying across iPhone, iPad, iPhone Duo, and Mac Catalyst.
- **Tight lifecycle coupling**: Covered-feed retention (`postsFeed`) and `CommandTargetLifetime` rely on explicit teardown (`forgetPostsFeed`) during stack resets and account switches to avoid retaining stale posts or credentials.
