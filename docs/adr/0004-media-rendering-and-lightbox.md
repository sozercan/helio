# ADR-0004: Media Rendering, Video Pipeline Lifecycle, and Lightbox

Status: Accepted

## Context

Helio displays images, animated GIFs, inline autoplaying videos, link previews, and a fullscreen swipe-through lightbox across feeds, post detail pages, and Picture in Picture (PiP). On iOS and Mac Catalyst, media surfaces face strict hardware limits (~16 simultaneous video decode pipelines), memory pressure from large images and multi-hundred-post feed timelines, subtle SwiftUI/UIKit gesture and lifecycle quirks, and foldable iPhone Duo safe-area constraints.

This ADR captures the architectural invariants governing media extraction, image downsampling, link preview caching, inline video lifecycle, fullscreen lightbox interaction, and Picture in Picture.

## Decisions

### 1. Media Extraction, Image Downsampling, and Layout Stability

Implemented in `Sources/HelioKit/components/Media/mediaExtractor.swift`, `Sources/HelioKit/components/Media/ImageMediaPost/ImageMediaPost.swift`, `Sources/HelioKit/components/Media/MediaPresenter.swift`, and `Sources/HelioKit/components/NukeOpt/FetchImageOpt.swift`.

- **Extraction precedence and crossposts**:
  - The post page builds its own embedded crosspost `Post` at the page's width (`Post.pageLayout`) and shows it as a secondary card under the title, so a crosspost's original is visible when the post is opened and the feed's card beside it keeps its own layout. The card renders the original in the layout it was measured for (compact when compact mode applies to it). In a feed row the original is always drawn Large, so it is measured Large there too (`PostSurface.alwaysLarge`). The page layout is rebuilt when a refresh brings a new embedded `Post`, since `Post` equality compares ids only. A size-only change rebuilds the original but carries over the page-owned copy's data, so a save or vote made on the card survives rotation, and the page relays the original out (as secondary) when text size or compact mode changes.
  - `mediaExtractor` branch order is load-bearing.
  - A crosspost is not a kind of media. Its original is its own `Post` (`PostHelioData.crosspostOriginal`), and `mediaExtractor` finds no media for the crosspost itself, because its fields often carry a bare `v.redd.it` URL without playable `media` metadata.
  - Embedded crossposts pass `fetchAvatar: false` because the outer post or page owns avatar registration for the entire embedded tree.
- **Deferred network fetches**: Building a post never contacts the site it links to. Link previews download their page when `PreviewLinkContent` shows, and Streamable and Redgifs videos are looked up when `MediaPresenter` shows (`Post.loadDeferredMedia()`), because outside sites may only be contacted for content the user views. When `fetchLinkMetadata` is `false`, linked Reddit posts, comments, users, and subreddits, which come from Reddit itself, wait until shown too.
- **YouTube oEmbed tolerance**: Reddit's YouTube oEmbed payloads frequently omit thumbnail, author, and dimension fields, so extraction requires only the video ID.
- **Privacy-preserving URL normalization**: Media URLs strip tracking parameters while preserving all remaining query parameters, because signed Reddit previews and token-gated CDNs fail to load without their query tokens.
- **ImageIO downsampling and GIF exclusion**:
  - Static images and thumbnails use ImageIO downsampling so large images are decoded directly at display size rather than decoded full-size and redrawn smaller.
  - GIFs are excluded from ImageIO thumbnail downsampling because it strips animation frames (`compactThumbnailsGIFs` preserves compact GIF thumbnail decoding).
  - Single images resize by `contentWidth` (narrower when height-capped) rather than square `aspectFill` (used by gallery cells), avoiding multi-fold pixel/memory blowup on wide images. Compact thumbnails and images without Reddit-supplied dimensions use a square frame.
- **Sized images instead of originals** (`SizedMedia.swift`):
  - `ImgExtracted.url` is always the original, used by fullscreen, Save and Share. `ImgExtracted.request` is what the feed and post page fetch: the smallest size Reddit offers (108 to 1080 pixels wide) that covers at least 80% of the pixels shown. The 80% lets a full-width image on a 3x iPhone (about 1200 pixels) use 1080. Anything needing more, such as a wide post page on Mac, fetches the original.
  - The pixels shown come from the image's real frame: a gallery cell's width and height, or for a tall single image the width left by the window's height. The window is used rather than the media height setting, so raising the setting doesn't leave a blurry image. Switching to Original does change the size needed, so `PostSurface.capsMediaHeight` makes it a relayout. Moving a window to a display with another scale does too, through `PostSurface.displayScale`. Feed images run edge to edge when the theme has no outer padding, so that width is used; the slightly narrower post page then picks the same size and reuses the feed's download.
  - Feed prefetch uses the thumbnails drawn by `ImageMediaPost`. When a row scrolls into view, it holds its original requests for itself and its neighbors in `@State`. Scrolling out of view, disappearance or loss of the row’s state releases them, even if `List` omits `onDisappear`. A layout change replaces the visible row’s requests when their cache keys change. The feed cancels each request when its last owner releases it. Compact shows the first image. Large shows up to four, replacing the fourth tile with a count when there are more than four images. The lightbox keeps the full gallery.
  - Reddit crops its sizes of very tall images to 1:2, so a size whose shape differs from the original's is ignored.
  - The original is therefore no longer in the cache when a post or the fullscreen viewer opens. The largest size already in the cache is shown until it loads, and stays if it can't. If a sized image fails to load, the original is fetched instead.
- **Downloads are found on disk at any size** (`OriginalImageDataCaching.swift`):
  - Nuke (12.8 and 12.9) saves each download once, unchanged, under its URL, but looks up a request with a decode size (`.thumbnailKey`) under a key that includes that size. Feed photos were therefore saved and never found, and were downloaded again after every launch. The pipeline's delegate looks such requests up under the key the download was saved with, and the image is still decoded at the requested size.
  - Only the disk lookup changes. A custom `cacheKey` would also change the memory cache, where images decoded at different sizes must stay apart. Storing the smaller images (`dataCachePolicy`) would keep extra copies of what the user viewed on disk.
  - Saving through a request with a decode size does nothing, because it would replace the original with a smaller copy.
  - ImageIO draws a cut-off JPEG or PNG with the rest gray instead of failing, and `DataCache` doesn't write atomically, so the app can be stopped halfway through a file. A file that doesn't end the way its format does counts as missing, so the photo is downloaded again and replaced. That includes a complete file with extra bytes at the end. Damage in the middle of a file, and a cut-off HEIC, aren't detected.
  - Clear Cache goes through the running pipeline's own `DataCache` (`ImagePipeline.clearCaches()`). Another `DataCache` for the same folder can't see downloads that are still waiting to be saved, so they would appear on disk after clearing.
- **Fullscreen photos are not kept in memory** (`URLImage.keepsInMemory`):
  - Originals opened in the viewer used to go into Nuke's memory cache, which keeps up to 512 MB. One 12-megapixel photo takes 47 MB, so the cache was full after 10 photos and stayed full after the viewer closed.
  - The viewer's pages hold the photos on screen and next to it, and the download stays on disk, so paging back or opening a photo again decodes it from disk instead of downloading it. The neighboring page decodes before it is swiped to. Feed images still use the memory cache.
  - The original is decoded at full size. Decoding at most 4096 pixels would need less memory for photos larger than that, but loses detail when zoomed in.
  - VisionKit keeps a photo in memory until its Live Text analysis is answered and ignores cancellation. When its service doesn't answer, every page would leave a decoded photo behind, so `LiveTextAnalyses` allows four unanswered analyses at a time. The others wait, and stop waiting when their page goes away.
- **GIFs play as video** (`LoopingVideo.swift`):
  - In the feed and on post pages a GIF plays from the mp4 Reddit makes of it (`preview.images[].variants.mp4`, or `s.mp4` in a gallery), because decoding GIF frames costs about ten times the main-thread time. It is silent, always loops, never keeps the display awake, and follows the GIF autoplay setting. In the background and behind the fullscreen viewer it pauses, or waits if that is where it first appears, by the same rule as feed videos (section 3). A GIF without an mp4, or whose mp4 can't play, plays as a GIF.
  - The mp4's address ends in `.gif`, so the asset is given its MIME type explicitly.
  - It stays an image (`MediaExtractedType.imgs`), not a video, so galleries, Save and Share keep the GIF. Fullscreen shows the video while the GIF loads, then switches to the GIF, whose frames `ScrubbableGIF` decodes off the main thread.
  - Prefetching a GIF that has an mp4 fetches only its poster.
  - A GIF played as a GIF (`OnScreenGIFView`) decodes on a display link, which UIKit keeps running when a page covers the view or its scene is in the background. The view therefore stops itself when it leaves its window (a pushed page, another tab) or its scene enters the background, and starts again when it returns. It reads both from UIKit rather than `scenePhase`, because a covered page may not get SwiftUI updates. The page behind the fullscreen viewer stays in its window, so `GIFImage` also stops while `lightBoxPresenter` shows a timeline. That is `nil` inside the viewer, so GIFs in its discussion keep playing. A stopped GIF keeps its decoded frames and continues from the same one, and the first frame is set as a still, so a GIF that has not played yet is never blank. The viewer's `ScrubbableGIFView` pauses in the background too. Both also restart on `didActivate`, because a view added while the scene is returning still reads it as being in the background.
- **Layout stability and no-crop tall images**:
  - `MediaSize` only holds positive sizes, so a missing width or height is `nil` instead of zero. An unknown YouTube size is 16:9.
  - The media height limit is `MediaHeightLimit.original` or a percentage of the window. Settings and backups still store it as one number, where 110 means original.
  - When Reddit omits image or video dimensions, media defaults to a square frame matching `getPostDimensions` so feed rows do not jump in height once media loads (`ImageMediaPost.swift`, `VideoPlayerPost.swift`).
  - Images taller than the height cap (common in landscape where the window is short) are letterboxed narrower and centered on a band rather than cropping their top and bottom.
- **`URLImage.==` includes `size`**: a layout switch can redraw a feed row in place before its post is laid out again, and the same image URL may serve both layouts. Without the size, a large post kept its compact thumbnail.
- **Post-page media size isolation**: `MediaPresenter` receives `pageMediaSize` from the post page's own layout rather than reading the shared post cache, preventing two open pages of the same post in different columns from overwriting each other's layout dimensions.
- **Observable invalidation hygiene**: `FetchImageOpt.reset()` guards state mutations so unchanged values are not republished, avoiding redundant `@Observable` view invalidations.

- **Third-party video hosts**:
  - Imgur `.gifv` links play as the `.mp4` file at the same path on `i.imgur.com`.
  - Redgifs links (`/watch/`, `/ifr/`, `i.redgifs.com/i/`) resolve through the same deferred path as Streamable (`HostedVideo`, `RedgifsResolver`). Helio gets a temporary anonymous token from `api.redgifs.com/v2/auth/temporary`, then fetches `/v2/gifs/{id}`; no account data is sent. Like Streamable's, the lookup waits until the post's media is on screen (`loadDeferredMedia()`), and only one token request runs at a time. A `reddit_video_preview` from Reddit is preferred whenever one exists. Both checks run before the generic image branches, so a Redgifs or `.gifv` link with a still preview still plays. A failed lookup shows a link card instead of a spinner.
  - A Streamable or Redgifs post keeps being that video while it is looked up, played or failed (`HostedVideo.State`). A failed one shows its page as a link card and keeps the reason. A lookup that failed on the network, or a video Streamable is still processing, is tried again when the post next appears, at most every 15 seconds. A removed or region-blocked video is not.
- **GIFs in comments**: Reddit's `![gif](giphy|ID)` syntax expands to `i.giphy.com` images, and bare `.gif` links are shown inline like other image links. `HelioMarkdownImageProvider` animates block-level GIFs with `GIFImage`. A GIF inside a line of text is drawn as SwiftUI `Text`, which can only show the first frame.
- **Save All** writes each image's original data as a Photos resource in one change, keeping GIF animation and PNG transparency. Images that fail to download are skipped rather than failing the whole save; the lightbox then says how many of the gallery were saved.

### 2. Link Previews and Open Graph Caching

Implemented in `Sources/HelioKit/components/Media/PreviewLink/PreviewModel.swift` and `Sources/HelioKit/components/Media/PreviewLink/PreviewLinkContent.swift`.

- **Shared model cache and download deduplication**:
  - `PreviewModel` shares a single model per link and layout (compact or full, which size the thumbnail differently) across window resizes and view rebuilds. `LinkMetadataLoader` guarantees at most one Open Graph download per page regardless of how many previews reference it.
  - Failed downloads are evicted from the cache so subsequent layouts can retry (with `LinkMetadataLoader` spacing out retries). Downloading starts only when `loadIfNeeded()` runs as the preview becomes visible.
  - `WebHTMLMetadata` checks the first 4 KiB once. When a byte order mark or HTTP header fixes the encoding as UTF-8 and the head already supplies nonempty `og:title`, `og:description`, `og:image` and `og:url`, later tags cannot replace those first values. It cancels the rest of the same request. Ambiguous markup, missing fields and uncertain encodings keep the normal 256 KiB limit so later declarations and higher-priority tags can still win.
- **Reference identity equality and refresh reloads**:
  - `PreviewModel` equality uses reference identity (`===`) rather than URL equality so a cached `Post.pageLayout` picks up a newly created model after a refresh when the prior model may have failed.
  - `PreviewLinkContent` keys its `.task` by `ObjectIdentifier(viewModel)` so a model swapped in by a refresh loads even when the view is already visible.
- **Off-main thread safety and scroll smoothness**:
  - `started` is guarded by a `Mutex` because post layouts are computed concurrently off the main thread.
  - Metadata updates intentionally omit animation because animated commits landing during feed scrolling cause scroll hitches.
- **Contrast and corner concentricity**: `PreviewLinkContent` uses the theme's `badge.statsText` color instead of `Color.secondaryText` to maintain 7:1 WCAG AAA contrast in High Contrast, and applies a 10pt thumbnail corner radius inside cards (16pt card radius minus 6pt padding) for concentricity versus 12pt in standalone compact rows.

### 3. Inline Video Lifecycle and Hardware Decode Pipeline Budget

Implemented in `Sources/HelioKit/components/Media/VideoPlayerPost.swift`.

- **View-scoped `AVPlayer` ownership**: `VideoPlayerHolder` (`@Observable`) owns a single `AVPlayer` via `@State` so `deinit` runs reliably when SwiftUI de-realizes a `List` cell (unlike `onDisappear`, which `List` fires unreliably). This bounds live player count to the `List` realization window, replacing an earlier design where append-only `PostHelioData` pinned `SharedVideo`-owned players alive until iOS froze video playback.
- **Hardware decode-pipeline budget (~16 simultaneous pipelines)**:
  - Because SwiftUI's `VideoPlayer` provides no teardown hook, inline feed/detail video uses a bare `AVPlayerLayer` (`PlayerLayerHostView` / `InlinePlayerLayer`) mounted only when the cell is visible and not in fullscreen. Off-screen cells render `Color.clear`, invoking `dismantleUIView` to release the `AVPlayerLayer` decode pipeline while leaving the shared cached `AVPlayer` intact for instant resume.
- **Only a video someone is watching keeps the display awake**:
  - `AVPlayer` keeps the display and the Mac awake while it plays unless `preventsDisplaySleepDuringVideoPlayback` is off. A feed or post-page video starts by itself, silently, and loops, so left on it would keep a Mac awake for as long as the app is open, and stop an iPhone's auto-lock. `VideoPlayerHolder` therefore turns it off.
  - The fullscreen viewer is the only place where someone starts a video, hears it or pauses it, so it turns the property on (`beginViewing`), and off when it closes or pages away (`endViewing`). A video that moves to Picture in Picture keeps it on until that ends. The holder remembers which viewer asked, so an earlier one ending can't turn it off under a newer one.
  - The viewer's page releases its videos only when its closing animation ends, about half a second after the row behind it may play again. The row therefore takes its player back as soon as the viewer starts to close (`takeBack`), so the late release can't pause it. A video on an AirPlay screen isn't taken back, because it would play on there without sound; it pauses when the viewer has closed.
  - A row's video pauses when its scene is in the background: a minimized or hidden window, a locked screen, or another app on iPhone. One that appears, reloads or is retried there waits. When its item is replaced there, the row pauses again, because AVFoundation can reject a pause during an item swap (see below). It continues from the same position as soon as the scene leaves the background, even if the window has no focus yet. `.inactive` doesn't pause, because on Mac that is any window without focus.
  - The page behind the fullscreen viewer stays in its window and gets no `onDisappear`, so its rows also pause while `lightBoxPresenter` shows a timeline, whichever post it shows, and reload and continue by the same rule. The presenter belongs to one window, so another window's feed plays on. It is `nil` inside the viewer, so videos in its discussion play.
  - Paging the viewer scrolls the feed behind it, so rows appear there. Such a video pauses after 5 seconds of playback (`settlingSeconds`); time spent loading, stalled or in the background doesn't count. Closing the viewer ends this, so a video that is still on screen when the viewer opens again pauses at once. AVPlayer fills a waiting video's buffer at its lowest quality and only moves up once it plays, so a video paused from the start was at 240p for about 5 seconds after the viewer closed, where the feed should be sharp. A GIF's mp4 has one quality and waits from the start.
  - Videos in the fullscreen viewer, in Picture in Picture or on an AirPlay screen are not paused, as someone may be watching or listening. When Picture in Picture or AirPlay ends in the background or behind the viewer, the row's video pauses then, so `PictureInPicture` and the holder's `isOnAirPlay` are observable. Returning to the app never restarts a fullscreen video the user paused.
- **Feed videos buffer 20 seconds ahead**: AVPlayer otherwise reads up to the whole clip, even for a paused row or one `List` builds ahead of time, so most of the data went to video nobody saw. `VideoPlayerHolder` limits every item it creates, including reloads and playlist recovery.
  - Of the lengths measured, 20 seconds is the shortest that adds no typical stall over an unlimited buffer when a connection drops for up to 12 seconds. At 5 and 10 seconds such drops stall, and on a slow connection the picture stays at a lower quality.
  - A shorter limit for rows that are paused or have just started saved more data, but lowered the quality on Mac. AVPlayer picks a video's starting quality from the data it loaded just before, and with 12 seconds or less it never saw enough to start one at 1080p.
  - The video watched in the fullscreen viewer, in Picture in Picture or over AirPlay has no limit. The viewer's next and previous pages keep it until they are shown: left unlimited, they can load a whole clip at low quality before it is opened, and then stay at that quality.
  - The picture size isn't capped (`preferredMaximumResolution`), because the cap saved no data in the feeds measured and would have to follow every row and window size change.
  - Only HLS follows the limit. AVPlayer downloads a direct mp4 (Redgifs, Streamable, Imgur) as before.
- **Synchronous disappear pause**: Pausing and seeking to zero on disappear runs synchronously so a deferred pause cannot execute after the cell reappears and freeze playback at 0:00.
- **Looping, stall recovery, and failure detection**:
  - `actionAtItemEnd = .none` keeps the player rolling at item end so seeking to `.zero` loops without pausing.
  - `AVPlayerItemPlaybackStalled` waits a 4-second grace period before reloading because transient buffer refills normally recover on their own (shared with `LightBoxVideo.swift`).
  - Because AVFoundation posts no notification when an item fails to become playable, KVO-backed `itemFailed` state triggers retries.
- **`v.redd.it` HLS playlist recovery** (`Sources/HelioKit/components/Media/RedditVideoPlaylistRecovery.swift`, `VideoPlayerPost.swift`, `mediaExtractor.swift`):
  - Reddit's CDN occasionally responds to `HLSPlaylist.m3u8` with a cached S3 403 while `DASHPlaylist.mpd` and the sibling `CMAF_<height>.m3u8` / `CMAF_AUDIO_<kbps>.m3u8` variant playlists remain reachable.
  - `mediaExtractor` retains the post's `dash_url` and direct MP4 `fallback_url` alongside the HLS URL. On HLS failure, `RedditVideoPlaylistRecovery` fetches `DASHPlaylist.mpd`, synthesizes an equivalent multivariant `.m3u8` referencing the absolute remote `CMAF_*.m3u8` playlists, and serves it in memory via an `AVAssetResourceLoaderDelegate` on a custom scheme (retaining adaptive streaming and audio without temp files or local-to-remote file restrictions).
  - Concurrent reloads coalesce onto an in-flight recovery without burning the retry budget; if the recovered playlist also fails, the player steps down to the direct MP4 fallback.
  - When a recovered item replaces the failed one, the holder resumes playback if the player was still moving, then runs the owners' callbacks last so the view that knows what the user wants decides. `LightBoxVideo` re-applies its own intent there (play if the user wants playback, pause if they paused), because AVFoundation can reject a pause during an item swap (`AVPlayer.RateDidChangeReason.setRateFailed`) and restore the old rate, which the holder alone would read as "was playing".
  - Once a feed row's automatic reloads are used up (`VideoPlayerHolder.gaveUp`), the row shows a Retry button that starts recovery over; it never retries on its own after that.
  - Images that fail to load are remembered by URL (`FailedImageLoads`) and not requested again for 15 s, then 1 min, then 5 min after repeated failures, so a broken image scrolling back into view doesn't refetch on every appearance. A success clears the entry; cancelled loads don't count.
- **Observer cleanup and view updates**:
  - `NotificationCenter` block observers are stored in a token bag and removed by token in `deinit` (`removeObserver(self, ...)` is a no-op for block observers), preventing leaks even when SwiftUI recycles cells without `onDisappear`.
  - `VideoPlayerPost.==` includes `contentWidth` and layout inputs so rotation and column resizes update video dimensions.
  - `UIAccessibility.isVideoAutoplayEnabled` is mirrored into `@State` so toggling the system Auto-Play Video Previews setting redraws the player.

### 4. Fullscreen Lightbox, Gestures, and Scrubbing

Implemented in `Sources/HelioKit/components/LightBoxImage/LightBoxImage.swift`, `Sources/HelioKit/components/LightBoxImage/LightBoxTimeline.swift`, `Sources/HelioKit/components/LightBoxImage/LightBoxGestures.swift`, `Sources/HelioKit/components/LightBoxImage/ZoomableImageView.swift`, `Sources/HelioKit/components/LightBoxImage/LightBoxOverlay.swift`, `Sources/HelioKit/components/LightBoxImage/LightBoxElementView.swift`, and `Sources/HelioKit/components/Media/MediaScrubbing.swift`.

- **Window-level presentation and sheet boundary**: `LightBoxPresenter` is hosted above the window's tab view so rotating or resizing (which rebuilds feed rows) does not dismiss an open lightbox. Inside sheets, `lightBoxPresenter` is `nil` because a presenter hosted above the tabs cannot cover a presented sheet.
- **Feed timeline, privacy, and read-state deduplication**:
  - `LightBoxTimeline.around` builds a swipe-through timeline from neighboring feed posts and falls back to the opened post's own media when outside a feed or viewing a crosspost's original.
  - A crosspost in the feed adds its original's images and videos to the timeline under the crosspost's own title, votes and comments.
  - Posts whose media is blurred, as NSFW or as a spoiler, are excluded from swipe-through timelines and appear only when opened directly.
  - `LightBoxPost` carries a `key` to distinguish posts so paging within a multi-image gallery does not re-mark the same post read.
  - `FeedRevealRequest` carries a unique `UUID` token so repeated scroll-to-post requests for the same `postID` still trigger change observers.
- **Windowed resource loading and index-keyed pages**:
  - `ForEach` keys lightbox pages by index rather than media identity because a feed can contain duplicate images.
  - Only pages adjacent to `activeIndex` load media, and `LightBoxMediaStore` creates and evicts GIF scrubbers and video players within that window so a feed lightbox spanning hundreds of pages holds only a few active resources.
- **Borrowed video players and audio-session handoff**:
  - `.video` optionally borrows the originating feed row's `VideoPlayerHolder` to continue playback seamlessly without reloading; neighboring posts leave it `nil`.
  - For borrowed players, the lightbox only retries items that remain failed and leaves early stops and stalls to the feed row to avoid conflicting reloads (`LightBoxVideo.swift`).
  - When paging between adjacent videos, the new video activates before the old one deactivates so the audio session is not dropped between them.
  - Only an audible fullscreen video interrupts other apps' audio. `PictureInPicture.fullscreenPlayers` counts active, unmuted lightbox videos, so a muted video keeps the mixing session (the user's music keeps playing) until it is unmuted, and muting or closing the last audible one hands audio back.
- **Safe areas, iPhone Duo geometry, and zoom stability**:
  - A Duo viewer can pair the current media with its thread. Laptop posture selects this automatically; a manual choice takes precedence for that presentation. The first view stays mounted across layout changes so the active page and player survive. The other pane shares the current post's screen state when available, and changes it when the timeline moves to a different post. Gallery controls use only the current post's pages. The zoom view preserves the visible center relative to the fitted photo, excluding the letterbox margins, then clamps the new offset to the resized canvas. The pane toggle sits opposite Close, including when the vertical bar moves Close to the leading edge.
  - `GeometryReader` wraps the outer lightbox rather than the pages `HStack` (whose width is the sum of all pages). `pageWidth` measures the lightbox container rather than the window because on a folded iPhone Duo it stops short of the status column, which `.ignoresSafeArea()` does not reach.
  - Because `.ignoresSafeArea()` zeroes SwiftUI safe areas inside the lightbox, `overlayInsets` reads `WindowMetrics.contentFrame` manually to keep the title and action buttons clear of the folded Duo's camera and status column. The insets are measured from the lightbox container's own edges, not the window's: the container already stops short of the status column, and counting it again (then doubling it for centered controls) made the controls wider than the screen, which pushed the leading-aligned title off the left edge.
  - The overlay follows the iOS 27 Photos viewer: no gradient or other shading over the media, only regular glass around the text and controls, without a tint. The title is a capsule level with Close, with one line for the title and one for the author, age and gallery position; tapping it shows the full title, flair and author link. Votes and comments share one capsule, the media actions another, and the playback position has its own above them. The two control capsules stack when they don't fit side by side.
  - Inactive vote arrows and the score stay white in the viewer (`votesOverMedia`), because gray arrows and an orange or blue score disappear into glass over bright media. The filled circle alone shows an active vote. Its arrow sits on that fill, not on the media, so it follows `readableSymbolColor` as elsewhere: white, or black on pale fills such as High Contrast's in dark mode, where white would fall below 3:1.
  - Paging clips to the viewer's bounds inside `.ignoresSafeArea()`. Clipping outside it cuts the media and the bottom controls at the safe area.
  - The control row centers under the media, up to 440pt wide. Each side spacer reserves the inset on its own edge, so a wide row shifts only as far as needed to clear the folded Duo’s status column.
  - The Close button overlay sits outside `.ignoresSafeArea()`. It sits top trailing, or top leading in a compact window with a vertical bar (folded Duo), away from the trailing bar. `LightBoxOverlay` reserves 68pt on both sides of the title, which keeps the title centered and clear of Close and the Duo pane toggle on either edge.
  - Plain-style overlay buttons apply their 44×44 hit target frame to the `Label` so the entire circle receives taps.
  - `ZoomableScrollView` sets `contentInsetAdjustmentBehavior = .never` (preventing a black safe-area band on touch, notably on the folded Duo's status column) and keeps `hostedView.frame` and `scrollView.contentSize` synced while unzoomed so the next pinch scales from the right baseline instead of a stale or zero size.
- **Gesture arbitration and scrubbing**:
  - UIKit gestures (`LightBoxGestures.swift`) handle hold-then-drag scrubbing (continuing to track the finger after cancelling the SwiftUI lightbox drag) and two-finger trackpad paging (accepting scroll events only so touch drags still reach the lightbox).
  - Plain horizontal swipes navigate media while hold-then-drag scrubs videos/GIFs; horizontal swipe threshold is capped at 200pt (half a phone width) so paging stays ergonomic on wide iPad and Mac windows.
  - `@GestureState` tracks active drags (`LightBoxImage.swift`, `MediaScrubbing.swift`) because cancelled SwiftUI drags skip `onEnded`, allowing `.onChange(of: dragging)` to reset `dragOffset` and `dragAxis`. In `ZoomableImageView`, `tapGesture` requires the hold gesture to fail so resting a finger to scrub does not toggle controls.
  - `MediaScrubbing` caps a full-width swipe at 60 seconds (`maxSecondsPerWidth`) while shorter clips span full width; elapsed time rounds down and remaining time rounds up so they always sum to duration. `VideoScrubber` uses adaptive seek tolerance (matching finger travel since the last seek) with latest-only coalescing during drags to avoid ~200ms exact-seek stalls, settling with an exact seek when the finger rests or lifts.
- **Accessibility and Mac command isolation**:
  - The action bar offers Live Text when VisionKit detects text or codes. While highlights are active, the bar yields to VisionKit's own controls and Quick Actions. Images without a post overlay keep the system button. The media store scopes this handoff by page index just like playback.
  - `LightBoxElementView` keeps Live Text recognized text and codes reachable to VoiceOver instead of collapsing them into the image's accessibility label.
  - `LightBoxImage` registers as covering its window (`.coversWindow(.viewer)`) so menu-bar commands cannot navigate the underlying post while the lightbox covers it.

### 5. Picture in Picture (PiP) Lifetime and Audio Handoff

Implemented in `Sources/HelioKit/components/LightBoxImage/LightBoxVideo.swift` and `Sources/HelioKit/components/Media/VideoPlayerPost.swift`.

- **Outliving the lightbox and feed row**: `LightBoxVideo` owns `layerView` (instead of the SwiftUI page view) and `PictureInPicture` retains strong references to the player holder and owner so PiP continues floating after the lightbox closes and even if the originating feed row is destroyed.
- **Delegate and observer lifetimes**: `LightBoxVideo` retains the `AVPictureInPictureController` delegate because AVKit holds it weakly. Loop observers remain registered until release (not deactivation) so videos keep looping in PiP, and observer teardown is deferred via `released` until PiP ends.
- **UI restoration and audio resume**: PiP restoration calls `completionHandler(false)` because the lightbox intentionally closed when PiP started. Because entering PiP from fullscreen skipped resuming other apps' audio, PiP teardown calls `scheduleAudioMixing(true)` when no fullscreen players remain.

## Consequences

- Bounding `AVPlayer` and `AVPlayerLayer` lifetimes to visible cells and a small lightbox window prevents hardware decode-pipeline exhaustion and unbounded memory growth across long browsing sessions.
- ImageIO downsampling, deferred media extraction, shared `PreviewModel` caching, and unanimated metadata commits keep scrolling smooth and network usage minimal, at the cost of strict ordering in `mediaExtractor` and explicit GIF/dimension edge-case handling.
- UIKit gesture bridges, manual iPhone Duo safe-area calculations, and model-owned PiP layers add targeted UIKit/AVKit complexity where SwiftUI's native abstractions cannot yet express required teardown, gesture arbitration, or lifetime semantics.
