# Ontology workaround audit

Audited at commit `7410bc65`. Every place found where code compensates for a model (type, identity, state, relationship or owner) that does not match the domain.

**Test used:** if the thing were modeled correctly, would this code be deletable, or a compile error to get wrong? Framework bugs, one-time wire decoding, caches and shipped-data migrations are excluded.

**How to read it**

- Bare file names are unique under `Sources/HelioKit`. Other paths are written in full.
- **Checked** means the claim was re-read against the source after the audit. **Traced** means one auditor followed it through the source and it was not re-checked. The app was not built or run, so no bug here has been reproduced in it.
- "ADR" says whether a decision record already describes the workaround.

## Status

All 44 roots have been addressed. The sections below describe the code as it was at `7410bc65`; paths and line numbers there no longer match. The decisions are in `docs/adr/`.

| Root | Now modeled by | Left as is, and why |
|---|---|---|
| 1 | `ThingID(kind, bareID)`, required everywhere an id is sent or matched | |
| 2, 5 | `Feed`, with capabilities as properties; `SubredditName` knows which names are user profiles | |
| 3, 4, 26 | `SubredditName`, `PerFeed`, one `layouts` map | |
| 6 | `RedditUser` and `AccountOwners`: data is owned by the Reddit user, and logout forgets it in one place | |
| 7, 8, 18 | `ThemeID`, colour roles with their own high-contrast values, imports merged over the default theme | |
| 9 | `SettingID` | |
| 10 | `CommentItem` and `MoreComments` | |
| 11 | `RedditCredential.signIn` and `CredentialDraft` | |
| 12 | `Membership { subscribed, favorite }` | `CachedSub` is still one row, because splitting it changes the CloudKit schema. Device favorites are shared by all accounts, and Home Screen shortcuts list only Reddit favorites. |
| 13 | `InboxItem` | |
| 14, 15 | `SearchSort` and `FeedQuery` | |
| 16, 30–36 | `Post.crosspostOriginal`, `HostedVideo`, `Sensitivity`, `Author`, `Score`, `MediaSize`, `MediaHeightLimit`, `RedditMarkdown`, `FlairLabel`, `AppURL`, `RedditLink` | A veiled Canvas tile opens the post instead of uncovering in place (ADR-0007). |
| 17 | `PostForm`, `Submission.Body` and one stored `PostDraft` | |
| 19, 20 | Keychain items saved one at a time; `CredentialSync` is outside the resettable preferences | Account selection and app lock still share `GeneralDefSettings`. |
| 21 | `ScreenAccount` and a required `account:` | |
| 22 | `ThingMarks` for read, vote, saved and hidden; `SeenPostStore` for storage | Reads stay device-wide. Unread mail already reconciles per sign-in. |
| 23 | `CommentThread` | A separately fetched copy of the same post doesn't show a new reply until it reloads. |
| 24 | `userCollapse`, with a computed default | AutoModerator collapses saved by a released version look like the reader's own, so they stay closed until opened once. |
| 25 | `PostSurface`, required wherever a post is laid out | Row layout is still stored on the shared `Post`, so one post in two feeds or windows shares it. Moving it out risks scrolling performance. |
| 27 | A non-optional subreddit on the post | |
| 28 | Loaded extensions compared with enabled ones | |
| 29 | `Page` and `RequestFailure` | |
| 37, 40, 41 | `Route`, `NavEntry`, `NavPlace`, `ScreenState` | A few pending requests remain (search focus, inbox), with the reasons in ADR-0001. |
| 38, 39 | `AppLock` and `AppCoordinator` | |
| 42, 43 | A reading session and a `WindowCover` per window | Links, notifications and quick actions still navigate a covered window, because they come from outside it (ADR-0001). |
| 44 | `HelioMacUpdaterInterface` for the updater | The perf shim's fakes stay (ADR-0008): replacing them could let a benchmark of an older checkout read the user's real accounts. |

Two entries below were wrong or already out of date when their fix was made: in root 10, the unfiltered call at `Post.swift:441`; in root 25, `refreshPost` dropping the feed's compact setting (its missing window height was real).

## A. Identity

### 1. A Reddit thing's id is one mutable, untyped string

**Root:** `GenericRedditEntity.swift:20-66`. `id` is the bare id plus the kind if one was passed ("abct1" or "abc"). `typePrefix` is passed as both "t3" and "t3_", so `fullname` guesses. `hash` uses `typePrefix`, `==` does not.

**Sites**

- Strip, add or guess a prefix: `Comment.swift:139,204,215,268`, `Post.swift:614`, `Message.swift:69-70`, `GenericRedditEntity.swift:48-60,141`, `fetchComments.swift:9,12`, `RedditInfoLoader.swift:160-161`, `fetchForYou.swift:61,104`, `CommentLinkContent.swift:343`, `CommentLinkFull.swift:50`, `MessageLink.swift:16`, `PostView.swift:132`, `RedditListingFeed.swift:274`, `ReportPostSheet.swift:206`, `SubmitPostSheet.swift:165`, `InboxNotificationTarget.swift:13-15`
- Prefix without its underscore: `mediaExtractor.swift:399,402,410`
- Wrong kind: `Message.swift:8` (every message is t1), `Multi.swift:14` (multis are t3)
- Always-true guard: `ReplyModal.swift:9,24`
- `highlightID` is bare, an entity id or a fullname: `openFromWebListener.swift:19`, `Nav.swift:387`, `RedditListingFeed.swift:275`, `CommentLinkFull.swift:51`, `Message.swift:72`, `InboxNotificationTarget.swift:78`; it keys the session at `PostView.swift:90`

**Breaks**

- **Checked:** `Comment.vote` always drops two characters. A comment built without a kind loses real id characters, so swiping to vote on a comment embedded in a link post sends "t1abc12" for "abc1234".
- **Checked:** a post reached through a link post votes as "t3abc123", without the underscore.
- **Traced, reachability unknown:** comment rows in profiles, Saved and the mod queue would send "t1_abc12", which can be someone else's comment. Touch is disabled on those rows; the accessibility vote actions may not be.

**Model:** an immutable `ThingID(kind, bareID)` required at init, with a derived fullname. ADR: no.

### 2. `Subreddit` stands for every kind of feed

**Root:** `consts.swift:19-22`, `Subreddit.swift:20-26`. Home, For You, Popular, All, Saved and Discover are `Subreddit(id: keyword)`; `a+b`, `mod` and `friends` are too. r/home is a real subreddit.

**Sites**

- Lists restating "is this real": `consts.swift:22`, `Router.swift:395`, `fetchSubPosts.swift:14-19`, `SubredditFeedDefSettings.swift:29-31`, `SubredditPosts.swift:23,26`, `GatedSubredditStore.swift:111`
- Escaping and unescaping `/r/name/`: `HelioIntents.swift:61`, `ReadingSessionAndDuoDivider.swift:182-183`, `Subreddit.swift:33-38`
- Disambiguating by lookup or nil data: `QuickAction.swift:64`, `Router.swift:361`
- `feed:` and `multi:` string encodings: `Router.swift:358-365,387-392`, `ReadingSessionAndDuoDivider.swift:34-35,97-108,164-174`
- Name-or-id view keys: `injectInTabDestinations.swift:60`, `SubredditsStack.swift:273`, `Subreddits.swift:75,103`
- Request switches and `"home"` as empty: `Subreddit.swift:228,235,238,240,382`, `fetchSubPosts.swift:70-71`
- "Not really a sub" guards: `Subreddit.swift:139,149,183,195`, `PostView.swift:316,579`
- Capabilities re-derived from the id: `SubredditPosts.swift:16,30-37,42-43`, `PostLayout.swift:28-34`, `FeedSwitcherMenu.swift:13-28`, `SubredditsStack.swift:238-250`
- `"subList"` meaning "no feed": `BehaviorDefSettings.swift:7,28,49`, `SubredditsStack.swift:240`, `ReadingPanels.swift:18-23`
- `"all"` meaning "unknown subreddit" or "search": `redditURLParser.swift:98,105,106,177`, `GlobalSearch.swift:46`

**Breaks**

- **Checked:** opening r/home from a link or a post's community tag builds `Subreddit(id: "home")` and shows the Home feed (`Nav.swift:225,388`, `PostLinkNormal.swift:50`, `PostContent.swift:32`). `Subreddit.named` avoids this but only intents, windows and Spotlight use it.
- **Checked:** `feedsAndSuch.contains` is case-sensitive, so `/r/All` is treated as an ordinary subreddit.
- **Checked:** a post opened from Home, Popular or All never offers "About r/x", because the post's subreddit is the feed object.

**Model:** `enum Feed { home, forYou, popular, all, saved, discover, subreddit(SubredditName), combined, multi }` with capability properties. ADR: yes, as a workaround (0001, 0003).

### 3. A subreddit's `id` changes meaning, so settings are keyed by any alias

**Root:** `GenericRedditEntity.swift:20-26` rewrites `id` when data arrives. `Subreddit.swift:371-389` picks whichever alias is already in `compactPerSubreddit`. `CachedSub+CoreDataProperties.swift:42` stores a fullname that `SubredditData.swift:192` reads back as an id. `User.swift:17-19` has the same drift.

**Sites**

- Key guessing: `Subreddit.swift:371-389`, `SubredditFeedDefSettings.swift:7-21,28-46,75-107,109-170`
- Alias plumbing: `RedditListingFeed.swift:48,106,121,125,190,228,235,364-365,615-635,700-720`
- Re-layout when the key changes: `RedditListingFeed.swift:392-398`
- Fallback to `subreddit_id`: `Post.swift:65,69,132`, `getPostContentWidth.swift:73`
- Per-post alias lookups: `PostContent.swift:42`, `LightBoxTimeline.swift:93`, `Search.swift:122`
- Merging two objects for one sub: `Router.swift:381-385`, `SubredditData.swift:86-93`, `Multi.swift:57`, `MultiInfoView.swift:83`
- `data?.display_name ?? id` and similar: `Subreddit.swift:28-40,139,149-150,188`, `PostView.swift:104`, `PostCommentsPrefetch.swift:59`
- Users: `User.swift:28,47,68,86`, `UserView.swift:47,102,118`, `Router.swift:270-274`

**Breaks**

- **Checked:** Canvas layout is lost. Open a subreddit by name and pick Canvas (stored as "swift"); open a post, which loads details into the same object; the key becomes `t5_…`, which is not in `canvasSubreddits`.
- **Traced:** Compact set from the sidebar is ignored where posts carry a name-only subreddit (multis, profiles).

**Model:** key settings by canonical name; keep loaded details separate from the reference. ADR: yes (0003).

### 4. There is no subreddit-name type

**Root:** a name is a `String` that may be `swift`, `Swift`, `r/swift`, `/r/swift/` or a URL.

**Sites**

- Five normalisers: `Subreddit.swift:28-40`, `UserCollectionsStore.swift:628-643`, `SubMetaFormatter.swift:6-19`, `GatedSubredditStore.swift:51-63`, `fetchSubPosts.swift:7-13`
- Prefix sniffing at request time: `fetchSubPosts.swift:71`, `fetchSub.swift:6`, `fetchSubRules.swift:6`, `searchInSubreddit.swift:8`
- Ad hoc case folding: `Router.swift:202,364`, `SubredditFeedDefSettings.swift:30`, `SpotlightIndex.swift:17`, `PostVisibility.swift:28`, `editMultis.swift:113,121,126`, `RedditInfoLoader.swift:72,162`, `MultiInfoView.swift:90`, `SubmitPostSheet.swift:173,192,210`, `QuickAction.swift:71`

**Breaks**

- **Traced:** the flair menu goes empty. Flairs are cached under "swift", details change the lookup to "Swift", the predicate at `RedditListingFeed.swift:52` is case-sensitive, and the once-per-session guard (`Subreddit.swift:160-161`) is lowercase, so nothing refetches.

**Model:** `struct SubredditName: Hashable`, parsed once, compared case-insensitively. ADR: no.

### 5. User profiles (`u_name`) are modeled as subreddits

**Root:** `SubredditData.swift:74`. `subreddit_type` is a raw string.

**Sites:** `fetchSubs.swift:24` (dropped from sync), `redditURLParser.swift:122-123` (name built by hand), `Subreddit.swift:238,240,382` (url used as address).

**Breaks**

- **Traced, both halves of the code checked:** a followed profile can't be unfollowed after a sync. The fetch filters it out, the sync deletes its row (`AccountListPersistence.swift:158-163`), and the toggle then reads "not subscribed" and subscribes again.

**Model:** `enum Community { subreddit, profile }` that builds its own path. ADR: no.

### 6. There is no account entity

**Root:** `RedditCredential.swift:15-33,73,113`. A credential UUID, or a hash of one sign-in, stands in for "Reddit user". `userName` is optional and no Reddit user id is stored.

**Sites**

- Data keyed by credential UUID: `RecentlyReadStore.swift:36,109,115,126,168,204,262`, `HiddenContent.swift:20,57,61,67`, `CachedSub+CoreDataProperties.swift:33,66`, `CachedMulti+CoreDataProperties.swift:17,67`, `AccountListPersistence.swift:384-391`, `PostVoteSync.swift:12,36,51,57,106-111,124,135,150`, `ReadingSessionAndDuoDivider.swift:11,48,90,195`, `Nav.swift:51,116,185-186,204`, `fetchMyMultis.swift:8,28`, `InboxNotifier.swift:51-53`
- Data keyed by sign-in: `HiddenContent.swift:19,24-29`, `GatedSubredditStore.swift:15-18`, `AccountListPersistence.swift:8-11,37`, `RedditInfoLoader.swift:23-26,35`, `SelectedAccountProfile.swift:11,62`, `InboxNotifier.swift:55-60`
- Both passed side by side: `RedditRateLimit.swift:16-20,39,59,64,68,72-76`, `WebSessionRouteFallback.swift:177-182,251-330`, `RedditAPI.swift:125-131,148-151,188-189,222-223,261,278-289,314-319,338-343,365`, `AvatarLoader.swift:17-20`, `FeedItemsManager.swift:118`, `RedditListingFeed.swift:158`, `PostReplies.swift:76`
- Composite keys and guards: `RedditCredentialsManager.swift:140,191`, `ComposerAccount.swift:17-20,22-27,36,43-50`, `ReplyModal.swift:97-99`, `SubmitPostSheet.swift:170-175,192,210`, `RedditWebLoginView.swift:15,18-20,43-53,88-90,99-103`, `cleanEntitiesWithNilCredentials.swift:5-22`, `newCredentialListener.swift:10-12`
- "Who am I", four ways: `ReportPostSheet.swift:6`, `MessageLink.swift:11`, `ModQueueView.swift:40`, `UserView.swift:45`, `Nav.swift:17-34`, `SwipeAction.swift:146`, `Comment.swift:224`, `Tabber.swift:55`, `PostView.swift:392`, `WithCredentialOnly.swift:59`, `ComposerAccount.swift:10`, `fetchSubPosts.swift:72-76`, `SubredditMyPostsTab.swift:25,68-70`, `Subreddits.swift:234`, `MultiLink.swift:21`
- Name backfill: `RedditCredential.swift:50-54`, `RedditCredentialsManager.swift:127-135,248-255`, `SelectedAccountProfile.swift:15,141-143`, `RedditAPI.swift:427-434`

**Breaks**

- **Checked:** "Guided replace" keeps the credential's UUID with no user check (`CredentialEditAssistantMode.swift:36-39`). Authorizing as someone else shows them the previous person's Recently Read, blocks and reading session.
- **Checked:** logout says "Helio forgets this account", but `RedditCredentialsManager.swift:292-305` clears only blocks. Recently Read and the reading session stay on disk.
- **Traced:** the same person signed in by API key and by web session is two accounts, with doubled notifications and badge.
- **Traced:** with two accounts on one API app, the credential link always edits the first.

**Model:** `Account { id: RedditUserID, name }` that owns its sign-ins; persisted data keys on it; logout is one delete. ADR: partly (0002, 0009).

### 7. Presets and imported themes share one string id space

**Root:** `ThemesDefSettings.swift:4-5`.

**Sites:** `defaultTheme.swift:423-428`, `AppContent.swift:29`, `removeDefaultThemeFromThemes.swift:4-6`, `Tabber.swift:130`, `AppearancePanel.swift:27,131,135,178`, `AppearanceDefSettings.swift:31-33`, `HelioTheme.swift:76`, `importTheme.swift:33-42`

**Breaks**

- **Checked:** importing a theme with id "default" reports success and is deleted at next launch; one with a preset's id selects the preset; re-importing an edited theme appends a duplicate and the old one keeps winning; two themes that both ship `bg.png` overwrite each other's image.

**Model:** `enum ThemeSelection { preset(PresetID), imported(UUID) }`, with one image folder per import. ADR: no.

### 8. Colour roles are recovered from hex values

**Root:** `defaultTheme.swift:29-61`; the high-contrast lookup is keyed by hex (`ColorSchemes.swift:40`).

**Sites:** `defaultTheme.swift:45,46`, `SwipeActions.swift:187`, `SwipeAction.swift:67`, `ThemeGallery.swift:4-7`, `fromHex.swift:6-27`

**Breaks:** **Traced:** Increase Contrast does not raise quote text in the default and accent themes.

**Model:** each role carries its own high-contrast variant. ADR: no.

### 9. A setting's identity is its English label

**Root:** `SettingsSearchResult.swift:13`.

**Sites:** `SettingsSearchResult.swift:43-96,113-124`, `Settings.swift:103,107,111`, and about 48 matching `.id("…")` literals across the settings panels.

**Breaks:** hazard only. **Model:** `enum SettingID`. ADR: no.

## B. One type for several things

### 10. "Load more" and "continue thread" stubs are `Comment`s

**Root:** `Comment.swift:326-370`, with magic `kind == "more"` and `id == "_"`.

**Sites:** `Comment.swift:134,139`, `CommentTree.swift:58-62,77-81`, `CommentLink.swift:66-73`, `CommentJumpNavigator.swift:38,54`, `CommentSearch.swift:19,49`, `Post.swift:475`, `CommentLinkMore.swift:20,43,71`, `CommentLinkFull.swift:50-54`

**Breaks:** **Traced, minor:** the check is missing at `Post.swift:441`, so stub ids are saved as seen comments.

**Model:** `enum CommentNode { comment, more, continueThread }`, which also lets real comment fields be non-optional. ADR: yes for the row key (0003).

### 11. `RedditCredential` is an API grant, a web session, a signed-out account and a draft

**Root:** `RedditCredential.swift:71-124`; `validationStatus` (`RedditCredential.swift:130-147`) guesses which.

**Sites**

- Coordinated fields: `RedditCredential.swift:35-67,76-82,88-109,172-174,193-202,222,240-246,250-264`
- Draft merged back: `RedditCredentialsManager.swift:246-264,266-290`, `RedditCredential.swift:126`, `RedditWebSession.swift:198-223`
- Request layer: `RedditAPI.swift:72,91-101,106,199,233,250`, `fetchSubPosts.swift:22-25,36`, `fetchForYou.swift:10-12`
- Validity filters: `RedditCredentialsManager.swift:69-71`, `WithCredentialOnly.swift:8-10`, `CommandTargets.swift:89-90`, `autoSelectCredentialIfNil.swift:6-9`, `GlobalDestinationsProvider.swift:23`, `SpotlightIndex.swift:94`
- UI branches: `RedditListingFeed.swift:42-49,96-99`, `CredentialPanelItem.swift:16-19,44,51,56`, `CredentialEditView.swift:13-15,19,57`, `CredentialEditAdvancedMode.swift:12-13,17,39`, `CredentialEditAssistantMode.swift:95`, `EditCredWhatToDoBanner.swift:11,28,130-143`

**Breaks**

- **Checked:** on a web-session account, open Advanced settings, type one character in App ID, delete it, and Save. The first keystroke runs `clearIdentity()`, so the working session is overwritten by an empty API-key account.
- **Traced:** deleting the selected account falls back to `credentials.first`, which can be signed out while a valid one exists.

**Model:** `enum SignIn { apiKey, webSession, signedOut }` on `Account`, plus a separate `CredentialDraft`. ADR: partly (0002).

### 12. `CachedSub` is a subscription, a multi member and a details cache; favorites live in two stores

**Root:** `CachedSub+CoreDataProperties.swift:9-34`; local favorites are whole `Subreddit` objects in `UserCollectionsStore.swift:30,223-242`.

**Sites**

- "Is this row a subscription": `Subreddits.swift:47,57,104,190,204,265`, `QuickAction.swift:84`, `SpotlightIndex.swift:99`, `SubscribeButton.swift:14`
- Row lifecycle rules: `AccountListPersistence.swift:133-142,158-164,182-188,199-206,362-382`
- Unknown flattened to false or faked: `CachedSub+CoreDataProperties.swift:41-66`, `SubredditData.swift:86-93,99-194`
- Choosing a favorites store: `SubredditInfo.swift:25,58-68`, `Subreddit.swift:43-52`, `StoragePanel.swift:99`

**Breaks**

- **Checked:** on About, the star does nothing for a Reddit favorite (`favoriteToggle()` returns without an entity) and otherwise writes only a local list the sidebar never reads.
- **Checked:** swipe-delete in the Favorites section calls the subscribe toggle, so it unsubscribes.
- **Traced:** "Found subs" lists multireddit members you are not subscribed to (`Subreddits.swift:183`).

**Model:** per-account `Membership { subscribed, favorite }`, separate from details and multi membership. ADR: partly (0003).

### 13. `Message` stands for DMs, comment replies, post replies and mentions

**Root:** `Message.swift:8,41-75`.

**Sites:** `Message.swift:66-75`, `MessageLink.swift:16,22-32,86-109`, `InboxNotificationTarget.swift:7-23`, `InboxNotifier.swift:101-115`

**Breaks:** hazard only, though the rules already differ: a notification highlights the reply, the inbox its parent. **Model:** `enum InboxItem`. ADR: no.

### 14. One sort type covers feeds, search and unsortable feeds

**Root:** `Subreddit.swift:291-325`; nil means "can't be sorted".

**Sites:** `Subreddit.swift:318-325`, `searchInSubreddit.swift:46-47`, `SearchSortMenu.swift:7-35`, `GlobalSearch.swift:101`, `SubredditPosts.swift:16,17,43`, `SubredditFeedDefSettings.swift:5`, `PostPageDefSettings.swift:5`

**Breaks:** **Traced:** searching inside a feed offers feed sorts that map onto other search orders ("Rising" sends `hot`), ignores the default search sort, and can save the choice as the feed's sort.

**Model:** separate `ListingSort` and `SearchSort`. ADR: mapping only (0003).

### 15. A flair filter conflates three kinds of filter

**Root:** `CachedFilter+CoreDataProperties.swift:46-48`; missing text is `"*"`.

**Sites:** `FeedItemsManager.swift:41-54`, `RedditListingFeed.swift:723-724`, `ScreenAction.swift:131`, `Subreddit.swift:199-225,276`, `searchInSubreddit.swift:42,63-69`

**Breaks**

- **Checked:** flairs harvested from posts are saved as `.modFlair`, which the menus hide.
- **Checked to the request:** a flair plus search text is sent as `flair:"X" OR text`. Reddit's answer was not tested.

**Model:** `FeedQuery { text, flair }`, joined with AND. ADR: partly.

### 16. A crosspost, and an unresolved video, are "media kinds"

**Root:** `mediaExtractor.swift:160,161,302-304`; `PostCanvas.swift:50-80,118-130` classifies media a second time.

**Sites**

- Crosspost arms: `MediaPresenter.swift:150-151`, `mediaExtractor.swift:173,188`, `LightBoxTimeline.swift:28`, `Post+Relayout.swift:68-72,105-124`, `Post.swift:171-185`, `PostLinkNormal.swift:68-87`, `PostLinkCompact.swift:82-87,117-119`, `PostContent.swift:93-100,161-164`, `getPostContentWidth.swift:126-129,144`, `FeedItemsManager.swift:419-428`
- Unresolved hosted video: `Post.swift:87,99-124,221-268`, `PostHelioData.swift:33-34,48-53`, `Post+Relayout.swift:37-43,58,63`, `MediaPresenter.swift:71-81,157`, `getPostContentWidth.swift:118-119`, `mediaExtractor.swift:75-81,110-112`, `RedgifsResolver.swift:14-19,70-130`

**Breaks**

- **Checked:** a brief network failure on Redgifs drops its failure reason to nil and turns the post into a plain link.
- **Checked:** Canvas marks any oEmbed (a tweet, say) as video.
- **Traced:** crossposted images are skipped when swiping the feed in the lightbox.

**Model:** `Post.media` plus `Post.crosspostOriginal`; `HostedVideo { unresolved, resolving, ready, failed(reason) }`. ADR: yes (0004, 0007).

### 17. A post submission is a bag of fields with its draft in two stores

**Root:** `submitPost.swift:32-43`.

**Sites:** `submitPost.swift:80-95,223-241`, `SubmitPostSheet.swift:30-40,199-206,217,225-227,234-236,275-284`

**Breaks:** hazard only. **Model:** `enum Body { text, link, image }` and one draft record. ADR: no.

### 18. Theme parts decode without knowing their role; the sheet surface is a Boolean

**Root:** `BadgeTheme.swift:51` (one type for feed and comment badges); `swiftEnvValues.swift:33,79` (`brighterBG`).

**Sites:** `AvatarTheme.swift:11-15`, `ThemeText.swift:12-14`, `LinesTheme.swift:16-18`, `CommentsTheme.swift:55`, `PostTheme.swift:27`, `HelioTheme.swift:72-83`; `themedListBG.swift:6,10,18,35-37,45,54`, `ThemedForegroundBG.swift:29,47`, `ColorSchemes.swift:20-26,38-39`, `ThemeGallery.swift:24-30`, `GlobalDestinationsProvider.swift:35`

**Breaks:** **Traced:** an imported theme that sets only a comment badge's spacing gets the feed badge's colours.

**Model:** merge imported JSON over the default theme, then decode; name `elevatedPage` and `elevatedRow` tones. ADR: decoding only (0007).

## C. Copies, ownership and lifetime

### 19. The launch-time credential list is treated as the whole keychain

**Root:** `RedditCredentialsManager.swift:67,86-96,171-180`; `CredentialStore.swift:77-85` deletes every key not in the list. The keychain syncs through iCloud by default.

**Sites:** `RedditCredentialsManager.swift:68,134,178,226,240,273,286,301,313`, `CredentialStore.swift:71-85,98-153`, `cleanEntitiesWithNilCredentials.swift:6`

**Breaks**

- **Checked, including the pinned KeychainAccess source (iCloud's own timing not tested):** with sync on, device A is running and device B adds an account. A's next token refresh calls `replace`, which removes B's item, and synced removals propagate.
- **Checked:** an entry that fails to decode is dropped at load, then deleted by the next save. `KeychainCredentialStore.load()` cannot report failure, so `savedAccountsAreUnreadable` is never set on iOS.

**Model:** per-item `upsert` and `delete`, with a typed load result. ADR: no.

### 20. Credential sync is a resettable reading preference

**Root:** `BehaviorDefSettings.swift:9`.

**Sites:** `exportImportSettings.swift:64-70` (import special case), `CredentialStore.swift:35`, `resetApp.swift:8,16-18`, `GeneralDefSettings.swift:9-13` (account selection and app lock share a struct), `PostPageDefSettings.swift:7`

**Breaks**

- **Checked, including the pinned KeychainAccess source:** with "Sync credentials" off, Reset preferences sets it back to on. At the next launch the store opens as synchronizable, and the next save, including a routine token refresh, rewrites every existing item as iCloud-synced. The alert says only that accounts are kept.

**Model:** a separate sync key owned by the credential store. ADR: no.

### 21. "Which account acts" is an optional that means "whoever is selected now"

**Root:** `altCredential: RedditCredential? = nil` (`RedditAPI.swift:171-216,298-345`), over one app-wide selection (`GeneralDefSettings.swift:9`).

**Sites**

- Re-resolving: `RedditAPI.swift:35,67-71,183-187,217-221,309-313,333-337,360-363`, `fetchSubPosts.swift:30-35,51`, `fetchForYou.swift:67-72`
- "Still the same account?": `User.swift:48-49,54,65-67,72,78`, `Subreddit.swift:65,76,104,127`, `UserView.swift:43,58-63,87,97-106`, `FriendsView.swift:47,59`, `Inbox.swift:31,70`, `ModQueueView.swift:44`, `SubredditWikiTab.swift:73`, `FeedItemsManager.swift:252,263,316`, `GlobalSearch.swift:61`, `HiddenContent.swift:93`, `ReportPostSheet.swift:12`, `InboxNotifier.swift:250`, `ComposerAccount.swift:1-50`
- Raw selection versus fallback selection: `RedditCredentialsManager.swift:73-84`, `NavCommands.swift:26`, `QuickAction.swift:69,82`, `ReadingSessionAndDuoDivider.swift:158`, `RedditListingFeed.swift:24,444,514,536-559`, `Post.swift:276`, `PostVoteSync.swift:51`, `RecentlyReadStore.swift:126,168,262`, `SubredditsStack.swift:177,212`, `fetchSubs.swift:13`, `Nav.swift:116,185`, `ReadingPanels.swift:31`, `RedditWebLoginView.swift:104`, `FriendsView.swift:78`, `MultiInfoView.swift:74,82`, `PostView.swift:392`, `SubredditMyPostsTab.swift:21`, `SubredditWikiTab.swift:22`, `UserView.swift:34,42,97`
- No account passed: `delete.swift:5`, `save.swift:5`, `vote.swift:5`, `fetchMoreReplies.swift:7`, `fetchUsers.swift:9`, `ReportPostSheet.swift:121,202`, `SubmitPostSheet.swift:137`

**Breaks**

- **Checked:** open Report or Crosspost as A, switch account in another window, send. It goes out as B.
- **Traced:** "load more replies" after a switch mixes B's votes into A's thread.

**Model:** a required `account:` parameter, held by each screen. ADR: partly (0002).

### 22. Per-user state is copied onto each fetched object

**Root:** `PostData.swift:100` (`helioSeen`), `Post.swift:18-23` (a new mutable `Post` per fetch), vote, saved and hidden inside wire types.

**Sites**

- Read state: `Post.swift:195-206,304-365,413-443,530-546`, `PostHelioData.swift:35-41`, `CommentLinkContent.swift:90,92`, `CommentJumpNavigator.swift:4-7`, `FeedItemsManager.swift:342`, `PostLink.swift:52,92`, `PostLinkNormal.swift:104`, `PostLinkCompact.swift:113`, `SwipeAction.swift:113`; never filled by `Post.swift:46`, `User.swift:37`, `Subreddit.swift:262`, `ModQueueView.swift:106`, `SubredditMyPostsTab.swift:83`, `mediaExtractor.swift:303`
- Vote sync between copies: `PostVoteSync.swift:1-157`, `Post.swift:20,43,529,606-642`, `PostLink.swift:61`, `PostContent.swift:145,161`, `Post+Relayout.swift:120-124`
- Hidden: `HiddenContent.swift:9-55,83-95`
- Unread mail: `SelectedAccountProfile.swift:57-89,144-158`, `InboxNotifier.swift:130-131,267,319-326,330-338,371-379`, `Inbox.swift:17,38-46,64-73,114-127`, `MessageLink.swift:72-78`, `Message.swift:28,61-62`

**Breaks**

- **Checked:** a post already read shows unread in a profile. Toggling it shows "read" but deletes the record and its Recently Read entry.
- **Checked:** marking a post read without opening it stores a comment count of 0, so the next load shows every comment as new.
- **Checked:** `saved` has no sync between copies, unlike votes.
- **Traced:** comment votes have no ordering, so a failed earlier vote can undo a later one.

**Model:** a per-account overlay keyed by `ThingID` (vote, saved, hidden, read) combined with immutable server data. ADR: votes (0003) and inbox (0009) only.

### 23. A comment's parent is a copy of an array, and no one owns the thread

**Root:** `GenericRedditEntity.swift:92-93` (`parentHelio: [Entity]?`).

**Sites:** `Comment.swift:9-12,20-41,149-179,293-307`, `PostView.swift:111`, `CommentTree.swift:7,61,124-125`, `CommentLink.swift:53,83`, `CommentLinkMore.swift:9`, `CommentSearch.swift:57-75`, `Post.swift:497-508`, `ReplyModal.swift:41-44`, `PostFloatingPill.swift:6,107`

**Breaks**

- **Checked:** deleting your own comment succeeds, but only filters the comment's private copy, so the row stays until refresh.
- **Checked:** replying to a post from the pill or inline bar shows nothing new; `PostView.swift:160,440` never pass `updateComments`.
- **Traced:** each refresh's roots keep the previous roots alive.

**Model:** a `CommentThread` with `insert`, `replace` and `remove`, using parent ids. ADR: no.

### 24. `collapsed` is one Bool for five causes

**Root:** `Comment.swift:347,369-370`; storage records presence only.

**Sites:** `Comment.swift:73-85,89-131`, `CommentLinkContent.swift:57,239-252,324-327`, `CommentJumpNavigator.swift:53-57`, `PostView.swift:378-380`

**Breaks:** **Checked:** the AutoModerator collapse is saved as if you did it, and "I expanded this" can't be stored, so it collapses again on refresh.

**Model:** `userCollapse: Bool?` plus a computed default reason. ADR: yes (0003).

### 25. Layout for one surface is stored on the shared `Post`

**Root:** `PostHelioData.swift:11-12,20-34`; sizes come from a global "active window" (`WindowMetrics.swift:7-12,58-65`, `NumbersScreenInfo.swift:5-24`, `CGSizeScreenSize.swift:5`).

**Sites**

- Rebuild and carry over: `Post+Relayout.swift:28-35,45-84,101-129,152-191`, `Post.swift:46-52,59-66,80-155,171-185,234-244`, `PostContent.swift:86-94,144,161-164`, `MediaPresenter.swift:36-38,54`
- Triggers and repair passes: `PostLink.swift:16,22`, `getPostContentWidth.swift:73,77`, `ShortPostLink.swift:33`, `PostView.swift:274`, `FeedItemsManager.swift:278-286`, `RedditListingFeed.swift:182,228,235,385-398,491-506`, `Search.swift:207-209`, `ModQueueView.swift:72,75`
- Defaults that hide a missing size: `Post.swift:18,83,132-136,241`, `Post+Relayout.swift:34,45,102`, `User.swift:24`, `Subreddit.swift:227`, `Multi.swift:17`, `FeedItemsManager.swift:115,282`, `getPostContentWidth.swift:5,69`, `mediaExtractor.swift:299`, `ImageProcessors+ScaleFixer.swift:8`
- Zero meaning "not measured": `ReadableWidth.swift:40,46,56,61,79-85`, `SubredditsStack.swift:315,327-335`
- Hinge rect re-interpreted: `SubredditsStack.swift:331-337`, `Settings.swift:16-24`, `ReadableWidth.swift:6-9`, `RedditListingFeed.swift:566-572`

**Breaks**

- **Traced:** `refreshPost` (`Post.swift:534`) lays a post out without its feed's compact setting or window height, so in split view the feed row can stay wrong until a resize.
- **Traced:** a crossposted image can be measured compact and drawn Large.

**Model:** `PostLayout(data, surface)` held outside `Post`, with a required surface. ADR: yes (0001, 0004, 0005, 0007).

### 26. Post layout is one choice stored as three facts

**Root:** `PostLayout.swift:3` exists, but storage is `defaults.swift:38`, `compactPerSubreddit` and a global compact flag.

**Sites:** `PostLayout.swift:36-67`, `PostLink.swift:16,22`, `getPostContentWidth.swift:57,73`, `Post.swift:65,69`, `Post+Relayout.swift:181,184`, `RedditListingFeed.swift:80,185,190,228,235,417,608,623,696,700`, `Search.swift:123`, `PostLinkNormal.swift:75`, `resetApp.swift:10-11`, `exportImportSettings.swift:76-80`

**Breaks:** **Traced:** search results are measured with r/all's layout and drawn with the global one.

**Model:** one `[FeedKey: PostLayout]` plus a default. ADR: partly (0007).

### 27. A post's subreddit has two owners

**Root:** `PostHelioData.swift:13-18` (a weak reference plus a strong one).

**Sites:** `Post.swift:28,35,50-51,143-147`, `RedditListingFeed.swift:227,587`, `PostContent.swift:93`, `PostLinkNormal.swift:69`, `PostCommentsPrefetch.swift:58`, `injectInTabDestinations.swift:51,55`, `SubredditsStack.swift:276,282`

**Breaks:** hazard only; two destinations render blank if it is nil. **Model:** a non-optional subreddit reference on the post. ADR: no.

### 28. Web extensions: "needs relaunch" is a sticky flag

**Root:** `WebExtensionStore.swift:29,127`, beside what is loaded in `WebExtensionRuntime.swift:26-27,34,38-48`.

**Sites:** `WebExtensionsPanel.swift:24-28,70,77`, `WebExtensionStore.swift:39-50,107-109`, `Nav.swift:378`, `Tabber.swift:124`, `WebPageScreen.swift:56,146`

**Breaks:** **Traced:** turning an extension off and on again still asks for a relaunch. **Model:** compare loaded ids with enabled ids. ADR: none found.

## D. Sentinels and missing values

### 29. Request failure and listing pages have no domain type

**Root:** API calls return `T?`, `([T]?, String?)?` or `Bool?`. "No account" is a fake TLS error (`RedditAPI.swift:187,221,313,337,371`); 403 and 429 are synthesized (`RedditAPI.swift:263`, `RedditRateLimit.swift:81`).

**Sites**

- Reason passed through a global: `GatedSubredditStore.swift:1-129`, `RedditAPI.swift:52,154,156-166`
- Views re-deriving the reason: `RedditListingFeed.swift:135-166`, `PostReplies.swift:76-80`
- Incompleteness side channels: `RedditAPI.swift:526,553`, `fetchSubs.swift:19`, `modActions.swift:84-97`, `ModQueueView.swift:102-103`, `fetchInbox.swift:50-54,61-73`
- Hidden-count side channel: `PostVisibility.swift:5-21,41`, `Subreddit.swift:231,258`, `GlobalSearch.swift:43,72,82`, `fetchForYou.swift:111`, `FeedItemsManager.swift:271-288`
- `Bool?` that is never false: `delete.swift:5`, `save.swift:5`, `vote.swift:5`, `readMessage.swift:5`, `unreadMessage.swift:5`; consumers `Post.swift:587,615`, `Comment.swift:244,269,296`, `Message.swift:25`
- Empty as success or failure: `fetchSubs.swift:9-13`, `RedditInfoLoader.swift:139`, `readMessage.swift:20`, `editMultis.swift:50,59-66`, `SelectedAccountProfile.swift:152`, `fetchForYou.swift:128-137`

**Breaks**

- **Checked:** a post in a gated subreddit shows "Couldn't load comments" with a retry that can't succeed; the stored reason is read only by feeds.
- **Checked:** a stored content warning takes precedence over any later, unrelated failure until a listing loads.

**Model:** `Result<Page<T>, RequestFailure>`. `ComposeResult`, `SubmitResult` and `WikiResult` already work this way. ADR: partly (0002).

### 30. Sample data stands in for "not loaded" and "not provided"

**Root:** `PostSample.swift:3-7`, `swiftEnvValues.swift:5-19` (environment defaults are a sample post).

**Sites:** `PostContent.swift:39,56-80,97-99`, `PostLinkNormal.swift:26-28,83-85`, `PostLinkCompact.swift:34-36`, `RedditListingFeed.swift:229-231`, `Search.swift:124-126`, `fetchUsers.swift:69-70,82-83`, `newReply.swift:6`, `Comment.swift:193`

**Breaks:** **Traced:** a post opened by link shows a made-up score, age and byline beside its spinner. A forgotten injection compiles and acts on the sample post.

**Model:** non-optional parameters, with loading as its own view state. ADR: no.

### 31. "Sensitive content" has no concept

**Root:** `PostData.swift:77,81` (two optional Bools, on the post and on its crosspost original). The only combined type is Canvas's (`PostCanvas.swift:88-116`).

**Sites:** `PostLink.swift:19`, `PostLinkNormal.swift:36,56,79`, `PostLinkCompact.swift:43,61,84-86`, `PostContent.swift:40-42,90,94,126`, `LightBoxTimeline.swift:92-95`, `SubredditFeedDefSettings.swift:113-140`, `ContentFilterDefSettings.swift:71-75`, `RedditListingFeed.swift:124-131,588`, `Search.swift:122`, `getTagsFromTitle.swift:11`, `PostLinkTitle.swift:55`, `getPostContentWidth.swift:163`, `ReportPostSheet.swift:190-192`

**Breaks**

- **Checked:** a post marked spoiler is veiled only in Canvas. Large, Compact, the post page and the lightbox show it with no veil or tag.
- **Checked:** the post page looks up blur only for the outer post, so a crosspost blurred in the feed by the original's setting can open unblurred.

**Model:** `PostData.sensitivity` and one `veil(settings)`. ADR: Canvas only (0007).

### 32. Hidden scores and deleted authors are magic strings

**Root:** `PostData.swift:15,116-118`; author is `"[deleted]"`.

**Sites:** score: `Badge.swift:190,284`, `VotesCluster.swift:10,66,116,136,140,148`, `PostData.swift:121`, `Comment.swift:386`, `CommentLinkContent.swift:152,466-467`, `PostLinkNormal.swift:123`, `PostLinkCompact.swift:129`, `PostContent.swift:78`; author: `Badge.swift:110-112,151,255`, `Avatar.swift:36`, `ReportPostSheet.swift:7`, `MessageLink.swift:29`, `CommentLinkContent.swift:447`

**Breaks:** **Checked:** Canvas prints and announces a hidden score (`PostCanvas.swift:244,261`). A deleted author still opens a profile.

**Model:** `Score = hidden | shown(Int)`, `Author = deleted | user(name)`. ADR: no.

### 33. Zero size means "unknown", and 110 means "Original"

**Root:** `mediaExtractor.swift:14`, `VideoPlayerPost.swift:164`; `PostLinkDefSettings.swift:39,51,58-61`.

**Sites**

- Zero: `mediaExtractor.swift:197-203,333-342,539,552,568-574,610`, `RedgifsResolver.swift:93`, `VideoPlayerPost.swift:264,274-276`, `ImageView.swift:9`, `mediaExtractor.swift:281,294`, `ImageMediaPost.swift:58-65`, `getPostContentWidth.swift:99-103,122`, `GalleryThumb.swift:18`, `MarkdownGIFImageProvider.swift:27`, `LightBoxElementView.swift:16,25`, `YTMediaPost.swift:22`
- 110: `ReadingPanels.swift:151-155`, `ImageMediaPost.swift:54,63`, `VideoPlayerPost.swift:273,278`, `getPostContentWidth.swift:75-76,104`, `exportImportSettings.swift:50`

**Breaks:** hazard, plus a **traced** squashed YouTube player if Reddit sends a width without a height.

**Model:** `MediaSize?` holding only positive sizes; `enum MediaHeightLimit`. ADR: sizes yes (0004), 110 no.

### 34. Markdown and flair are raw strings that each view interprets

**Root:** two flair grammars (`Badge.swift:66-77`, `FlairParser.swift:16`) and no Reddit-markdown type.

**Sites:** `External to Internal Links.swift:5-8,162`, `PostContent.swift:43,72`, `CommentLinkContent.swift:283,462-463`, `StringToMD.swift:5`, `ShortPostLink.swift:16`, `MessageLink.swift:38`, `ComposeMessageSheet.swift:77`, `SubredditLink.swift:36`, `UserLink.swift:29`, `UserView.swift:141`, `SubredditInfoTab.swift:28`, `Post.swift:157-168`, `PostCanvas.swift:101`, `PostLinkTitle.swift:58`, `getPostContentWidth.swift:167`, `Badge.swift:13-21,165,262`; decoding entities again in views: `PostLink.swift:74`, `PostLinkNormal.swift:151`, `PostLinkTitle.swift:47`, `PostCanvas.swift:59-83`, `CommentLinkContent.swift:388`

**Breaks**

- **Traced:** a self post that starts with a markdown spoiler prints it in plain text in the feed.
- **Checked with a script:** a `:token:` after emoji is not stripped, because `Badge.swift:71` uses a character count as a UTF-16 length.

**Model:** `RedditMarkdown` and `Flair { segments }`, built at decode. ADR: partly (0005, 0007).

## E. Links, navigation and windows

### 35. `helioapp://` means Reddit route, any website, credential handoff or theme file

**Root:** `External to Internal Links.swift:100-133` rewrites every web link's scheme; `redditURLParser.swift:4` models only Reddit targets.

**Sites:** `redditURLParser.swift:14,91,152-162`, `Nav.swift:292,299-314,353,385,394-396`, `openFromWebListener.swift:33-47`, `newCredentialListener.swift:8-16`, `themeImportingListener.swift:18-27`, `CredentialEditAssistantMode.swift:88-110`, `CredentialEditAdvancedMode.swift:88`, `MarkdownCodeMask.swift:23`, `App/helio-everywhere/src/openHelioEverywhere.js:1-52`, `App/helio-everywhere/src/OpenInHelioBanner/openInHelio.js:1-35`

**Breaks**

- **Checked:** a credential link opened with no editor showing opens the credential sheet and also hands `https://?appID=…&appSecret=…` to the web opener. That URL has no host, so nothing should be sent, but the secret reaches the browser path.
- **Checked:** `http://` links in markdown are reopened as `https://`, so http-only sites fail.
- **Traced:** opening a theme file also opens a bogus web page.

**Model:** `enum AppURL { reddit, web, credential, themeFile }`, parsed once; markdown keeps the original URL. ADR: rewriting yes (0001, 0004).

### 36. A link post's Reddit target has its own, weaker parser

**Root:** `mediaExtractor.swift:63-73,162-165,377-419`, although `RedditURLType` already exists.

**Sites:** `MediaPresenter.swift:94-149`, `mediaExtractor.swift:177-191,378,390`, `PostLinkCompact.swift:82,117`

**Breaks**

- **Checked (path split confirmed with a script):** a link post to `https://www.reddit.com/r/foo/comments/` has three path parts, and `pathComponents[3]` traps. Laying out a feed that contains such a post crashes the app, unless an earlier branch (such as a usable preview image) handles it first. `redditURLParser.swift:139` guards the same case.
- **Checked:** share links (`/r/foo/s/…`) and wiki links become subreddit cards; `notreddit.com` passes the host check.

**Model:** `.linked(RedditLink)` built from `parseRedditURL`. ADR: no.

### 37. One-shot requests are stored as state

**Root:** `RedditListingFeed.swift:20` (`forceRefresh: Binding<Bool>?`) and similar.

**Sites:** `RedditListingFeed.swift:428-435`, `UserView.swift:21,394,404-406`, `Inbox.swift:22-37,49-54,78,80,95`, `Nav.swift:97-112,126,128-150,214,243`, `WindowState.swift:14,18,41-70,266`, `QuickAction.swift:54,57,92`, `CommandTargets.swift:31,62-65,98`, `Search.swift:213-230`, `PaneSearchable.swift:16-24,63-67`, `InboxNotificationTarget.swift:39-68`

**Breaks:** **Checked:** on a profile, pick section A then B before A loads. The flag is already true, so B is never fetched: A's items sit under B's heading, and the next page asks for B with A's cursor.

**Model:** make the section part of `reloadKey`; send refresh as a call. ADR: partly (0001).

### 38. App lock is a per-window blur radius

**Root:** `AppContent.swift:15`.

**Sites:** `AppContent.swift:13-14,41-58,68`

**Breaks:** **Checked:** after a cancelled authentication the content is blurred but still takes taps, with no retry until the app changes phase. Menu commands and links never consult the lock. **Unverified:** whether cold launch asks at all, since 0 also means "unlocked", and whether sheets are blurred.

**Model:** app-wide `AppLock { locked, authenticating, unlocked }`, starting locked, with an opaque blocking cover. ADR: no.

### 39. App-wide work is owned by each window

**Root:** `Tabber.swift:116-131,143-146,151-163`, `AppContent.swift:23,30-34,59-66`.

**Sites:** `HelioScene.swift:23-25,32-38`, `MacUpdater.swift:14,57-59`, `SpotlightIndex.swift:63-64`, `SelectedAccountProfile.swift:118-120`, `RedditCredentialsManager.swift:195,210-215`, `checkForOnboardingStatus.swift:6-14`, `Onboarding.swift:39-40`

**Breaks:** **Traced:** two signed-out windows both show onboarding, and closing one leaves the other.

**Model:** an app-level coordinator, with onboarding derived from app state. ADR: no.

### 40. A screen's place (router and column) isn't a value

**Root:** `swiftEnvValues.swift:45,94`, `Nav.swift:15,36`, `Router.swift:91,93,181`; nil means "not split", "unknown" or "forgot".

**Sites:** `SubredditsStack.swift:56-61,102,105,119,170,181,204,264-297`, `Settings.swift:58-60`, `injectInTabDestinations.swift:19-24`, `CommandTargets.swift:38,108-113,212-223`, `MacTabToolbar.swift:73-86`, `Nav.swift:16-24,38,227,339,359,381`, `PostView.swift:252,579`, `WebPageScreen.swift:15-17`, `PostLink.swift:190-191`, `LightBoxOverlay.swift:147`, `ImageMediaPost.swift:45,124`, `VideoPlayerPost.swift:249,390`, `LightBoxTimeline.swift:67,160`, `LightBoxImage.swift:13,42,171`

**Breaks:** **Traced (the omitted argument is checked):** a new post from the feed opens over the current post instead of replacing it (`SubmitPostSheet.swift:166`). The multireddit editor lands in the post column (`MultiLink.swift:24`).

**Model:** a non-optional `NavPlace`. ADR: partly (0001).

### 41. Navigation entries carry live objects and don't own their screen's state

**Root:** `Router.swift:108,257-309`.

**Sites**

- State matched up again after a layout switch: `ScreenStates.swift:1-205`, `SubredditsStack.swift:25,30,40,84-95`, `RedditListingFeed.swift:51,59-62,451-464`, `PostView.swift:27-91,241-251`, `UserView.swift:15-30,396-398`, `WebPageScreen.swift:8-21,26,49`, `CommandTargets.swift:33,38-60,232-240`
- Parallel route types and converters: `WindowState.swift:254-277`, `ReadingSessionAndDuoDivider.swift:5,97-119,150-186`, `QuickAction.swift:5-61`, `InboxNotificationTarget.swift:3`, `SpotlightIndex.swift:16-24`, `Nav.swift:224-239,384-392`, `openFromWebListener.swift:12-32`, `Router.swift:74-79,270-274,278,286-287,331-341,359-392,395`, `Subreddits.swift:65-87`

**Breaks:** hazard only. **Model:** an id-only `Codable Route`, held in an `Entry` that owns its model. ADR: yes (0001, 0006).

### 42. One reading session per account, though sessions belong to windows

**Root:** `ReadingSessionAndDuoDivider.swift:10,37-60`.

**Sites:** `Nav.swift:51-52,113-120,168-210`, `Router.swift:74-83,103-104,108-133,183-184,331-341`, `ReadingSessionAndDuoDivider.swift:62-86,121-148`, `SubredditsStack.swift:208-236`, `RedditListingFeed.swift:38,68-69,442-447,509-564`, `ReadingPanels.swift:27-39`

**Breaks:** **Traced (the store's single slot per account is checked):** with two windows, the last feed visited overwrites the other's saved place.

**Model:** scene-stored session derived from the router path. ADR: none found.

### 43. "What covers this window" has no single model

**Root:** `CommandTargets.swift:125-153`.

**Sites:** fake targets: `UserTags.swift:163`, `LightBoxImage.swift:369`, `ReportPostSheet.swift:91,186`, `SubmitPostSheet.swift:133`, `ReplyModal.swift:277`, `ComposeMessageSheet.swift:115`; checks: `NavCommands.swift:10,13-21,30,117-134`, `MacTabToolbar.swift:71,108,116-118,159`, `CommandTargets.swift:72,76,94,156,176,191`, `InboxNotificationTarget.swift:55-68`

**Breaks:** **Checked:** Back and the Go menu's tab commands skip the check (`NavCommands.swift:87-100`), so they navigate behind an open composer.

**Model:** a per-window presentation stack that every navigation command must consult. ADR: partly (0001, 0007).

## F. Tooling

### 44. Contracts that exist only as strings

**Root and sites**

- Mac updater called through selectors: `MacUpdater.swift:12,13,25,42-47,51,60-62,69,94-97`; the lint that compensates is `Tools/repo-check/Sources/RepoChecks/Checks.swift:253-323`. A shared `@objc` protocol deletes it.
- Perf shim fakes app concepts for lack of a seam: `Tools/perf/Shim/HelioPerfShim.swift:30-62,83-85,137-183,186-288`. An injectable transport and credential store, plus a "setup finished" state, delete most of it.

**Breaks:** hazard only. ADR: yes (0006, 0008).

## Considered and rejected

- Framework workarounds: tab selection echo, active-window tracking, Mac toolbar diffing, share-sheet transition polling, AVFoundation recovery, the keychain helper, WebKit's synthetic window.
- Boundary decoding: `ListingData.skippedChildren`, tolerant `SubredditData` decoding, gallery recovery, web-session route fallback.
- Real concurrency state: `AccountListPersistence` tickets, `FeedItemsManager` load flags, token refresh coalescing.
- Caches (`CachedDefaults`, theme and markdown caches) and migrations of shipped data (`UserCollectionsStore` legacy keys, legacy drafts, removed presets).
- Dead code, not workarounds: `hoverWorkaround`, `helioHidden`, `postDimensionsForcedNormal`, `forceNonBrighter`; `fetchSavedPosts` and `wipeAllCredentials` have only test callers.

## Not covered

Tests were searched, not audited. Not read: `App/HelioUITests`, the extension's popup and styles, `Sources/HelioKeychainService`, `Tools/perf/Sources`. Skimmed only: small leaf views (icons, sliders, gesture helpers) and `TranslationSheet.swift`. No live Reddit response was tested.
