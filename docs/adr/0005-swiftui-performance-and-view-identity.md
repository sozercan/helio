# ADR-0005: SwiftUI Performance, View Identity, and Layout Invariants

Status: Accepted

## Context

Helio renders long, media-rich Reddit feeds and deeply nested comment trees across iPhone, iPad multitasking, folded and unfolded iPhone Duo, and resizable Mac Catalyst windows. In SwiftUI, naive `@Observable` usage, repeated Markdown parsing, unthrottled relayouts during live window resizing, or shared web/media state between side-by-side columns quickly cause frame drops, redundant network fetches, and broken playback or selection behavior.

This ADR captures the performance, view-identity, text-scaling, and layout invariants that keep scrolling and resizing responsive while preserving media state and cross-platform layout fidelity.

## Decisions

### Entity Identity and Observation

- **Entity identity is a pair of constants**: In `Sources/HelioKit/models/RedditEntities/GenericRedditEntity.swift`, `identity` and its joined `id` are `let`s set at init.
  - *Why*: Views do not observe identity changes, and reading an observed property on a generic `@Observable` class constructs a key path at runtime on every access—a cost that rows, `ForEach`, and `==` would otherwise pay on every `id` lookup. Storing the joined `id` also eliminates repeated string allocations on the hot `Identifiable` path.

### Post Relayout, Media Reuse, and Multi-Column Isolation

Implemented in `Sources/HelioKit/models/RedditEntities/Post/Post+Relayout.swift`:

- **Re-extract only width-dependent or compact-dependent media**:
  - On width changes, only `.imgs` is width-dependent (image requests are sized for the column). Link previews, videos, and embeds are not re-extracted, avoiding redundant link-preview metadata fetches and preserving playback state. YouTube thumbnails are refreshed via `relayoutingParts`.
  - On compact/large row toggles (`dependsOnCompact`), only images (thumbnail requests) and link previews differ; async-resolved media such as Streamable videos are preserved rather than discarded.
- **Relayout embedded reposts in place**: Embedded reposts are laid out in place instead of re-extracted, because re-extracting would instantiate a new embedded post and lose its vote state and resolved previews.
- **Isolate post page layout from feed row layout**: `pageLayout` is cached independently for a post page's `contentWidth` and window height (recomputed when width, window height, or the row's media change) without mutating the feed row's own layout. This prevents mutual relayout loops when a post is open beside its feed in a multi-column layout.
- **Share non-YouTube media with the feed row, but isolate YouTube players per page**: Post pages re-extract width-dependent images at the detail column's size while sharing link previews and videos with the feed row so previews stay intact and videos keep playing seamlessly. Each post page gets its own `YouTubePlayer` (`PageYouTubePlayer`), created once per video for as long as the page is shown—never shared with the feed row or another page—because showing two views of the same post simultaneously (such as a post beside its feed, or a post at the feed column's root beside its thread) would share a single `WKWebView` and playing in one would pull the video out of the other.
- **Debounce relayouts during live window resizing**: Post relayout waits for column width or window height changes (media height is capped by window height) to settle before running, because resizing a Mac window emits size updates every frame. Full relayouts also run when compact mode, content text size, or theme title styling changes, since those affect every row.

### Content Text Scaling and Dynamic Type

Implemented in `Sources/HelioKit/globals/ContentTextScale.swift` and `Sources/HelioKit/globals/Defaults/defaults.swift`:

- **Mirror Dynamic Type in a thread-safe global (`ContentTextScale`)**: Content text (post titles, bodies, comments, meta lines, and link previews) scales with the system text size like `UIFontMetrics`, keeping theme sizes unchanged at the default text size and leaving controls and icons at fixed sizes. Because feed titles are measured off the main thread, the active text scale is stored in `ContentTextScale`—synced from the SwiftUI environment via `trackContentTextScale()`—rather than read from a main-thread trait collection.
- **Apply `trackContentTextScale()` at the app root before feeds load**: The root view must install `trackContentTextScale()` before feeds fetch and measure their first posts so initial row measurements use the window's actual text size and user adjustment.
- **Read `contentTypeSize` instead of `dynamicTypeSize` in content views**: Content views must read the custom `contentTypeSize` environment value (which applies Settings > Appearance > Text Size via `ContentTextScale.adjusted(_:by:)`) rather than SwiftUI's `dynamicTypeSize`.
- **Cap `.meta` text at `.accessibility2`**: Titles and bodies wrap and follow Dynamic Type all the way up, but `.meta` lines stop at `.accessibility2` because beyond AX2 a post's stats overflow beside its `•••` and vote buttons on iPhone.
- **Handle Mac Catalyst's lack of Dynamic Type**: Mac Catalyst has no system Dynamic Type and `UIFontMetrics` does not scale there. Accordingly, `adjusted(_:by:)` starts from `.large` (the baseline the Mac layout was designed for), Settings > Appearance > Text Size serves as the sole text-size control on Mac, and scaling uses a custom `macScale` multiplier following iOS's body style sizes.
- **Store `contentTextSizeAdjustment` under its own `Defaults` key**: `contentTextSizeAdjustment` is persisted as a standalone `Defaults` key rather than a field on an existing settings struct, because adding a new field to an existing `Codable` settings struct would break decoding of previously stored user settings.

### Markdown Caching, Text Selection, and View Sizing

- **Skip unnecessary Reddit rewrites**: On a cache miss, `formatForMarkdown` checks for `/` (URLs and mentions), `&` (entities), `!` (spoilers and GIFs), `*` (processing images) and `[` (links). Even relative links stay on the full path because the two masking passes can affect nested destinations. MarkdownUI still parses the returned text. Keep the check in sync with new rewrites.
- **Cache formatted and parsed `MarkdownContent`**: In `Sources/HelioKit/components/Markdown Handling/RedditMarkdown.swift`, text rewritten by `formatForMarkdown` and parsed into `MarkdownContent` is cached by text and spoiler state. Feed and comment rows re-evaluate on every state update and every scroll back into view, so caching ensures each body is formatted and parsed once.
- **Branch on concrete `TextSelectability` types**: In `Sources/HelioKit/components/Markdown Handling/Helio MD.swift`, selectable vs. non-selectable Markdown bodies branch on SwiftUI's concrete `.enabled` and `.disabled` types instead of a dynamic conformance. SwiftUI reads `TextSelectability.allowsSelection` at the type level (`static var allowsSelection`), so a single custom conformance cannot toggle selection on and off.
- **Size `LiveTextInteraction` to the window, not the image or screen**: In `Sources/HelioKit/components/LiveTextInteraction.swift`, `intrinsicContentSize` returns the window's bounds rather than the image's size or `UIScreen.main.bounds`. This lets SwiftUI size the view by its frame while remaining accurate when the window is smaller than the screen (iPad multitasking, Mac windows, and folded iPhone Duo).

### Measured Findings (`Tools/perf`)

- **XCUITest isn't a timing tool**: its accessibility snapshots took about a fifth of the main thread and added hitches, so measured scenarios are driven from inside the app (the perf shim's `open`/`scroll` commands). `simctl openurl` stops at an "Open in Helio?" prompt; the shim's `open` doesn't.
- **Task priority**: on a busy device iOS can hold `.background` tasks for many seconds; comments took 0.5 to 30 s to load until their fetch stopped running at background priority. Work the user waits on runs at `.userInitiated`, supporting work at `.utility`, and `.background` only for work nobody waits on.
- **Generic `@Observable` entities**: `GenericRedditEntity` builds a key path at runtime on every observed read; reading identity in `==`, `ForEach` and per-row lookups cost about a tenth of main-thread time while scrolling. Don't read observed properties of every post or comment in a main-thread loop, and don't search `entities` linearly per row.
- **Defaults**: `Defaults[key]` and `@Default` decode JSON on every read, and each `@Default` sets up an observer per view instance, so rows read settings through `CachedDefaults` or once per `body`.
- **One list row per feed entity**: `RedditListingFeed` wraps each entity, a post's divider included, in one `VStack` and uses padding in place of row insets. The divider keeps a 1 pt minimum height, as its own row had. Its line is `1 / displayScale` high, because a post's height can end between pixels and a half-point line would then draw one or two pixels thick. When an entity could add zero, one or two rows, SwiftUI visited every loaded entity to count rows, so each new page froze the feed for longer the deeper it was. `ForEach` content in long lists must be a single view, not a `Group`, `switch` or `if` at the top level.
- **Long list inserts**: an animated insert of a long `List` builds and measures every new row in one frame (a ~230 ms stall for a comment thread); insert without animation.
- **List rows with a fixed view count**: a row whose `body` is a top-level `if`/`else`, or uses the conditional `.if` modifier, has no fixed number of views, so `List` builds every row to count them; an explicit `.id` on a `ForEach` row does the same. Rows in long lists have one top-level container with the condition inside, and pass an optional to modifiers such as `listRowBackground` (`SubItem`).
- **Scrolling**: what's left is mostly SwiftUI creating and sizing `List` cells; the next wins are simpler row view trees, not app logic.
- **Mac resize**: each resize step costs about 250 ms with a post open and 110 ms without, all in `NavigationSplitView`'s column transition updating every column's `List`; removing app-side body updates didn't move it.
- **Image decoding**: Nuke decompresses only what its decoder returns, so the last processor's image must be display-ready. `ScaleFixer`'s redraw does that; a scale-only copy cut memory but moved format conversions, and stalls, onto the main thread. Size image requests to what's drawn: filling a square made a wide feed image about three times the pixels shown.
- **Core Data in rows**: a view that needs one subreddit's saved state fetches only that subreddit through `CachedSub.rows(fullname:)`. When every Subscribe button fetched all saved subreddits, two seconds of scrolling search results on an account with 10,000 subscriptions spent about 850 ms in stalls, against 70 ms now. The request matches any account, because the account comes from the environment and isn't known in `init`; `membership` then picks the current account's rows.
- **Request batching**: Reddit requests go through the shared loaders that batch, dedupe and cache (`AvatarLoader`, `RedditInfoLoader`, `AccessTokenRefresher`), never per row or per post; retries are only for `RequestFailure.isTransient` failures.
- **Mac timing noise**: timings drift between batches as machine load changes; measure base and head back to back and re-measure base before calling a difference real.

## Consequences

- Scrolling, `ForEach` diffing, and live Mac window resizing avoid avoidable runtime key-path construction, repeated string/Markdown work, and per-frame relayout thrashing.
- Multi-column layouts can display a feed and an open post simultaneously without relayout ping-pong, lost repost state, re-fetched link previews, or YouTube playback hijacking.
- New content views must remember to read `contentTypeSize` (not `dynamicTypeSize`), new settings must preserve `Defaults` `Codable` compatibility, and any future media types added to `Post` must explicitly declare whether they depend on column width or compact mode in `Post+Relayout.swift`.
