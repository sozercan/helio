# ADR-0002: Reddit API, Authentication, Credential Lifecycle, and Privacy

Status: Accepted

## Context

Helio is a privacy-focused Reddit client with no app-level backend. It supports keyless sign-in via Reddit's web session alongside opt-in user-supplied OAuth API keys, multi-account switching, concurrent background requests, and strict Reddit rate-limit budgets. Authentication, token refresh, request routing, caching, and listing decoding must maintain strict per-account isolation, prevent cookie or secret leakage, and handle Reddit's undocumented protocol quirks safely.

## Decisions

### 1. Keyless Web-Session Authentication & Cookie Isolation

- **Web-session token exchange** (`Sources/HelioKit/models/Credentials/RedditWebSession.swift`, `Sources/HelioKit/views/Settings/views/Credentials/WebLogin/RedditWebLoginView.swift`): By default, users sign in on `reddit.com` inside `RedditWebLoginView`. Helio stores the session's `reddit.com` cookies in the keychain and exchanges them at Reddit's web token service (`accounts.reddit.com/api/access_token`) for ~24 h OAuth bearer tokens usable on the standard `oauth.reddit.com` REST API.
- **Public desktop web client ID** (`Sources/HelioKit/models/Credentials/RedditWebSession.swift`): Token exchange uses the public client ID of Reddit's desktop web site (`token_v2`), which has no secret and is sent on every signed-out `reddit.com` page load. It is the only real Reddit client ID allowed in code.
- **Strict cookie isolation** (`Sources/HelioKit/views/Settings/views/Credentials/WebLogin/RedditWebLoginView.swift`, `Sources/HelioKit/models/Credentials/RedditWebSession.swift`):
  - `RedditWebLoginWebView` uses a fresh, non-persistent cookie store so every sign-in starts signed out and never shares cookies with other views or sessions.
  - Token-mint requests set `httpShouldHandleCookies = false` and pass session cookies explicitly via the `Cookie` header so they never enter the shared cookie store.
- **Token service authority & Reddit JWT quirks** (`Sources/HelioKit/models/Credentials/RedditWebSession.swift`):
  - Reddit sets `reddit_session` even for signed-out visitors, and the token service still returns a valid anonymous bearer token rather than an error. Cookie presence therefore does not prove sign-in; the token service response and JWT `sub` claim are authoritative (a `loid` prefix identifies a logged-out anonymous visitor).
  - An unreadable JWT returns `.failed` rather than `.signedOut`, preserving the user's stored web session on parse failures.
  - Cached web-session tokens are verified against the active `clientID` via the JWT `cid` claim. A mismatch forces a fresh mint because `oauth.reddit.com` answers blocked older client IDs with a `403` block page instead of `401`.
  - `failedMintCooldown` throttles retries after a token-mint failure so API requests do not hammer the token service during an outage or refusal.
- **Web login browser mechanics** (`Sources/HelioKit/views/Settings/views/Credentials/WebLogin/RedditWebLoginView.swift`, `Sources/HelioKit/models/Credentials/RedditWebSession.swift`):
  - Cookies are read from `WKHTTPCookieStore` rather than via page JavaScript (which `reddit.com` restricts).
  - Cookie polling is required because Reddit's sign-in form submits via XHR without navigating, which `WKNavigationDelegate` callbacks alone miss. `reportedSession` caches the last reported cookie so a signed-out visitor cookie is not re-sent to the token service every poll tick, and `finish()` returns `false` for visitor cookies so the browser keeps watching.
  - Provisional-navigation errors are filtered: only failure of the initial sign-in page leaves the user with no UI; popup and post-load errors are ignored.
  - OAuth sign-in popups (Apple/Google) keep their window opener as an overlay until closed; other new-window links (such as the privacy policy) load in place so swiping back returns to sign-in.
  - Navigation back and interactive dismiss are disabled during `.finishing` because saving closes the sheet automatically and leaving mid-save is unsafe.
  - Signing in to an account already saved in Helio updates that existing credential ID rather than creating a duplicate. `apiAppID` is cleared before setting identity because mutating `apiAppID` resets identity. `signIn` calls `/api/v1/me` directly rather than `fetchMe` to avoid switching the active account before the credential is saved. After `save()`, `updateMe()` is triggered explicitly because a signed-out account lost its profile and re-selecting the same credential ID does not reload it.
- **Web-session rotation vs. sign-out** (`Sources/HelioKit/models/Credentials/RedditCredential.swift`):
  - When Reddit signs a web session out, `webSessionCookies` becomes `nil`, keeping the credential record waiting for re-authentication rather than deleting it.
  - Direct replacement of `webSessionCookies` rotates `webSessionID` (treating it as a new sign-in), whereas `updateWebAccessToken` restores `webSessionID` after atomically merging rotated cookies (cookie rotation belongs to the same web grant).

### 2. Opt-In API-Key OAuth Credentials

- **Secondary path** (`OnboardingAPIIntro`, `CredentialsPanel`, `CredentialEditView`, `WithCredentialOnly`): every entry point leads with web sign-in, and API keys are offered only as "an API key you already have". Reddit stopped issuing self-service API keys in late 2025 and announced on 30 Sep 2026 that the public Data API closes to unregistered apps from 2027, so a new user usually can't create a key. Existing keys keep working for as long as Reddit honours them.

- **Client ID validation** (`Sources/HelioKit/models/Credentials/RedditCredential.swift`): API-key credential validity keys off the 22-character app ID alone without requiring a client secret, supporting both installed-app credentials (no secret) and legacy web-app credentials (22-character ID plus secret).
- **HTTPS OAuth redirect** (`Sources/HelioKit/models/RedditAPI/RedditAPI.swift`): Reddit requires an `https` redirect URI for web-app keys. Helio uses a static HTTPS redirect page (`https://sozercan.github.io/helio/auth-success`) that forwards the query to `helioapp://auth-success` for `authorize` to handle.

### 3. Credential Concurrency, Single-Flight Refresh & Account State

- **Secret-free authorization identity** (`Sources/HelioKit/models/Credentials/RedditCredential.swift`): `AuthorizationID` is stable across access-token renewals, changes when the OAuth grant or client is replaced, and never retains raw client secrets or refresh tokens.
- **Single-flight token refresh & waiter ownership** (`Sources/HelioKit/models/Credentials/AccessTokenRefresher.swift`, `Sources/HelioKit/models/Credentials/RedditCredential.swift`):
  - Token refreshes coalesce single-flight per OAuth client/grant, including across duplicate saved credential records. Cancelling one waiter does not cancel the shared refresh.
  - A known rejected token is never reused, while a forced renewal can coalesce onto a newer in-flight token.
  - Each waiter owns its persistence policy (`saveToken`) and merges results (including web-session cookie rotation or sign-out) only into its captured installed grant—looked up by grant ID, never by current selection—and scoped to the requesting `AuthorizationID` so stale refreshes never clobber newer edits.
  - Updates merge only the token field into the live record (never overwriting with a captured credential snapshot). A monotonic `lastRefresh` guard prevents a delayed shared-refresh waiter from restoring an older rejected token, and a compare-and-clear guard prevents a delayed rejected waiter from clearing a newer successful renewal.
  - `isFresh` applies a 100-second early-expiry safety margin to cover requests already in flight.
- **Synchronous mutations & lease-guarded background persistence** (`Sources/HelioKit/models/Credentials/RedditCredentialsManager.swift`):
  - Credential mutations and their persistence/profile side effects complete synchronously within the same main-actor turn.
  - A lock-based authorization lease allows background persistence to commit only while a grant remains installed, without blocking main-actor selection reads. Grant invalidation acquires this lease before publishing replacement credentials so an in-flight commit can never overwrite a replacement account's write.
  - Saving an edited credential draft preserves untouched background-rotated web-session cookies/token/grant and preserves any `userName` backfilled by `/me` while the editor was open. Legacy `backfillUserName` checks grant identity and emptiness so it never overwrites user edits or another grant.
  - `selectionIsSaved` is checked separately from `selectedCredential`'s fallback to the first account because views keyed by the raw stored UUID (such as the subs list) would render empty if the stored ID points to a deleted or missing-keychain credential.
  - Launch and account-switch subscription/multi syncs are throttled to at most once per hour (local subscribes update immediately and pull-to-refresh syncs immediately). The `subsSyncedAt` key includes `userName` so re-authenticating a credential as a different account triggers a fresh sync, and the background task captures the credential explicitly because selection can change before it runs.
- **Profile state ownership & credential-gate escape hatch** (`Sources/HelioKit/models/Credentials/SelectedAccountProfile.swift`, `Sources/HelioKit/models/RedditAPI/user/fetchMe.swift`, `Sources/HelioKit/components/WithCredentialOnly.swift`):
  - `SelectedAccountProfile` owns the selected account's profile state; `fetchMe` and other API calls remain stateless and only return data.
  - `authorizationID` is separately observable so UI detects account switches even while both profiles are `.loading`, and account switches clear the previous account synchronously before starting the new fetch.
  - `WithCredentialOnly` shows `AccountSwitcherMenu` on the credential-gate screen because the Me tab's switcher sits occluded behind it, preventing users from being trapped on a signed-out account.

### 4. Reddit API Protocol, Rate Limiting, Batching & Data Integrity

- **Per-request account pinning & retry policy** (`Sources/HelioKit/models/RedditAPI/RedditAPI.swift`):
  - Account selection is resolved exactly once per request (including when both endpoint construction and dispatch depend on the account) so retries and token renewals remain pinned to that account and an absent account never becomes a deferred "use whoever is selected later".
  - Transient retries keep forwarding `rejectedToken` because a captured credential snapshot (`altCredential`) still holds the stale rejected token.
  - Only dropped connections and intermittent `5xx` errors are retried. `4xx` (other than `401`), `429`, and decode failures are never retried because they fail identically and still count against Reddit's rate limit.
- **Windowed rate-limit tracking & optional-lookup shedding** (`Sources/HelioKit/models/RedditAPI/RedditRateLimit.swift`, `Sources/HelioKit/models/RedditAPI/user/AvatarLoader.swift`):
  - Helio tracks each account's request budget from `x-ratelimit-*` headers to avoid sending requests into a `429` window.
  - Within a window, remaining counts merge monotonically (`min`) so slow, out-of-order HTTP responses cannot lift a limit or clear a `429`. A 5-second `sameWindowSlack` tolerance accommodates whole-second header granularity and response latency before a later reset starts a new window.
  - Budgets are kept per Reddit host. Web-session requests reach `www`, `old` and `api.reddit.com` as well as `oauth.reddit.com`, each answering with its own `x-ratelimit-*` headers, so an exhausted fallback host must not hold requests to the others. A request checks the budget of the host it is sent to; "rate limit reached" messages report any exhausted host.
  - Below `lowRemaining` (10 requests left), optional lookups (avatars) are shed until the next window so core feed and comment requests keep the remaining budget. Skipped or failed avatar batches are not cached in `withoutAvatar`, allowing later screens to retry.
- **Requests the app never makes**: flair emojis come from each post's and comment's `author_flair_richtext` rather than a per-subreddit `/api/v1/{sub}/emojis/all` lookup; avatar lookups are skipped when the theme hides avatars; returning to the app re-checks the profile and inbox only when they are over 5 minutes old. Comments load 100 at a time and "load more" expands up to 100 replies (Reddit's `/api/morechildren` cap) so long threads need fewer requests.
- **Batching, caching & per-account isolation** (`Sources/HelioKit/models/RedditAPI/shared/RedditInfoLoader.swift`, `Sources/HelioKit/models/RedditAPI/user/AvatarLoader.swift`, `Sources/HelioKit/models/RedditAPI/user/fetchUsers.swift`):
  - `RedditInfoLoader` batches up to 100 items per `/api/info` request (Reddit's fullname-list cap), coalesces concurrent lookups, and caches results for a few minutes. Everything is strictly per account because responses include account-specific votes, saves, subscriptions, and private-subreddit visibility. `fetchInfoThings` takes a non-optional captured `RedditCredential` so `nil` never falls back to a later selection, and `self.accounts` is cleared on flush so credential snapshots are retained only for pending/in-flight work, never in the cache.
  - `AvatarLoader` batches up to 100 IDs per `/api/user_data_by_account_ids` request, coalesces concurrent lookups, and caches once per session across feeds, comments, and crossposts. Comment-tree avatar population (`fetchUsers.swift`) performs one batched lookup and a single main-queue hop for the entire tree rather than per-comment hops.
- **Lossy listing decoding & destructive-sync safeguards** (`Sources/HelioKit/models/RedditAPI/RedditAPI.swift`, `Sources/HelioKit/models/RedditAPI/shared/RedditInfoLoader.swift`, `Sources/HelioKit/models/RedditAPI/subs/fetchSubs.swift`):
  - `ListingData` and `RedditInfoLoader` decode children one by one so a single unexpected Reddit item is skipped rather than failing the whole page or batch.
  - When zero children decode, `ListingData` throws so union decoders (such as comments responses using `Either<Listing<PostData>, Listing<CommentData>>`) can fall back to the alternate listing type.
  - `ListingData.skippedChildren` records skipped items; callers treating a listing as complete must check it. `fetchSubs.swift` fails the entire fetch (returning `nil`) if `skippedChildren > 0` or any page fails, preventing Core Data sync from deleting subscriptions that were skipped or on failed pages.
- **Endpoint quirks** (`Sources/HelioKit/models/RedditAPI/multis/fetchMultiPosts.swift`): Multireddits do not support a `/best` sort endpoint (Best exists only for the front page and subreddits), so `.best` requests the multireddit's bare `.json` default listing.

### 5. For You Feed

- **Source** (`Sources/HelioKit/models/RedditAPI/subs/fetchForYou.swift`): Reddit's personalized For You feed has no Data API endpoint. Helio loads the same HTML fragment `reddit.com` does, `www.reddit.com/svc/shreddit/feeds/interest-home-feed?feed=for-you&render-mode=partial`, with the account's web-session cookies (`.cookie(host: "www.reddit.com")`), so it stays a request to Reddit made as the user and nothing else. A device-side recommender (closed PR #39) was rejected: it guessed rather than showing Reddit's picks, and cost about 11 requests per rebuild.
- **IDs only**: the fragment is used only for post IDs, in order. `<shreddit-ad-post>` and posts marked `promoted`/`is-promoted` are left out. The posts themselves come from one batched `/api/info.json` request through the usual web-session routes, so votes, saved state and media match every other feed. It asks for `.json` because `oauth.reddit.com/api/info` without it answered session cookies with a 200 HTML page; forcing `www.reddit.com` instead worked for a few hours on 2026-12-13 and then got the same HTML page, while `oauth.reddit.com/api/info.json` kept answering. Posts Reddit reports as `hidden` are dropped and counted in the feed's hidden-post tally, so a page of only hidden posts moves on to the next page instead of ending the feed. A lookup that returns no posts at all fails the page (the error row) for the same reason. An open or restored For You on an account without a web session (switching to an API-key account) becomes Home, since Retry can never load it.
- **Paging**: the next page uses the `after` cursor from the fragment's own `interest-home-feed?after=` link (`base64("t3_<id>")`), so it matches Reddit's even when the last post was promoted or dropped. If that cursor can't be decoded, the last post ID in the fragment is used. A fragment without an `interest-home-feed?after=` link is the end of the feed.
- **Signed-out guard**: with dead cookies Reddit still answers 200 with generic posts. A fragment that has posts but no `user-logged-in` attribute on any tag (attribute names only, so a title or body that mentions it doesn't count) fails the page (the error row) rather than passing those off as the user's For You.
- **API-key accounts** have no web session, so the For You tile, feed switcher entry and fetch are limited to web-session accounts (`RedditAPI.supportsForYou`).
- **Cost**: each page is two requests, the fragment on `www.reddit.com` (about 600 KB for 25 posts) and `/api/info.json` on `oauth.reddit.com`. The fragment's markup is not a public contract, so a fragment with no post IDs fails the page (the error row with Retry) instead of reading as an empty feed, and a fixture test pins the expected shape.

### 6. Post Submission and Image Uploads

- **Image posts** (`Sources/HelioKit/models/RedditAPI/subs/submitPost.swift`) follow Reddit's own flow. `POST /api/media/asset.json` returns an upload lease for Reddit's media bucket on Amazon S3 (`reddit-uploaded-media.*.amazonaws.com`). The image goes there as a multipart form, and `/api/submit` (`kind=image`) points at the uploaded key.
- That bucket is the one non-`reddit.com` host Helio contacts on the user's behalf. Helio uploads only to an `https` lease whose host matches it (`RedditAPI.isRedditUploadHost`), and the upload carries only the lease's own fields, with no Reddit token or cookie.
- Images are decoded and re-encoded as JPEG before upload, which removes EXIF metadata such as GPS location.
- `/api/submit` answers an image post with a `websocket_url` on `*.redditmedia.com` instead of a post ID. Helio opens that socket (`wss` to that host only) and waits up to 30 s for a `success` message carrying the new post's URL or a `failed` one. The draft is kept until one arrives.

## Consequences

- **Strong privacy and account isolation**: Session cookies never enter the shared cookie store, caches and requests are strictly scoped to captured accounts, and `AuthorizationID` avoids retaining raw secrets.
- **Resilience to concurrency and Reddit quirks**: Single-flight refresh, monotonic token/rate-limit updates, lease-guarded commits, lossy per-item decoding, and strict complete-listing checks prevent race conditions, silent account cross-talk, rate-limit exhaustion, and destructive subscription loss.
- **Maintenance burden on web-session protocol**: Because keyless web-session auth relies on Reddit's web login flow, XHR submission, `reddit_session` cookies, and JWT `sub`/`cid` claims, changes to `reddit.com` login or token endpoints require updating `RedditWebSession` and `RedditWebLoginView` while keeping opt-in API keys working independently.
