# ADR-0006: Mac Catalyst Toolbar, In-App Web View, Web Extensions, Sparkle Updater, and Keychain Service

Status: Accepted

## Context

Running Helio as a native-feeling Mac Catalyst app alongside iOS/iPadOS introduces platform constraints that standard UIKit/SwiftUI APIs do not cover out of the box:

- A split-view sidebar shifts leading and centered `NSToolbar` items when switching tabs, and modal sheets do not disable toolbar validation automatically.
- `SFSafariViewController` leaves the app on Mac, covers both columns on iPad/iPhone Duo, and cannot run user-installed WebKit web extensions.
- WebKit's `WKWebExtension` runtime cannot unload extensions until relaunch, refuses to run in ephemeral/non-persistent data stores, and requires a browser window/tab host abstraction.
- Sparkle is an AppKit framework that Mac Catalyst cannot link directly, while Helio's privacy model requires update checks to be strictly opt-in and cryptographically verified on ad-hoc signed Mac builds.

This ADR documents the architectural decisions and platform invariants for Mac Catalyst window chrome, `WebPageScreen`, the WebExtensions runtime/store, and the Sparkle updater bridge.

## Decisions

### Mac Catalyst Window Toolbar

Implemented in `Sources/HelioKit/views/Tabber/MacTabToolbar.swift`:

- **Trailing-aligned tabs, hidden window title, and column-aligned actions**: When the Posts tab shows its split-view sidebar, the window toolbar begins after the sidebar, which shifts leading or centered items horizontally on tab switches. Pinning the tab switcher to the trailing edge (which never moves) and hiding the window title prevents horizontal jumping, while `Tabber` hides UIKit's tab bar on Mac. The Posts tab uses the standard leading Mac sidebar button instead of SwiftUI's button inside the subscriptions list. Per-screen actions (sort, filters, subreddit info, account switcher) register with `CommandTargets` and live in the window toolbar above their owning split-view column (after the split view's tracking separators) rather than in a navigation bar below the toolbar.
- **Overflow priority and expanded tab representation**: Screen actions use `.low` visibility priority so they spill into the overflow menu first in narrow windows. The tab switcher uses `.user` priority and sets `controlRepresentation` via KVC (an AppKit property absent from Catalyst headers that the toolbar item group still responds to) so tabs remain tabs instead of collapsing into a pop-up button.
- **Diff-based reconfiguration and dynamic menu dispatch**: Toolbar items are reconfigured only when their visible appearance changes, avoiding repeated toolbar relayouts and menu rebuilds on every screen state update. Buttons and menu items resolve the live `ScreenAction` at invocation time—menu items dispatch by index path (`path`) into the item's current action—so cached `UIMenu` instances stay valid without rebuilding when only closure captures change.
- **Manual validation under modal coverage**: Modal reply sheets leave the toolbar clickable around them, and AppKit's automatic toolbar validation would re-enable items that have a target and action. `autovalidates` is therefore disabled and `isEnabled` is managed manually (matching menu bar behavior), reading only the observable part of the window's cover (`WindowCover.isShown`: reply, full-screen viewer, or app sheet) so observation tracking updates the toolbar when modal coverage changes.

### In-App Web View (`WebPageScreen`)

Implemented in `Sources/HelioKit/views/WebPageScreen.swift`:

- **In-app routing**. Unless the user chooses the [default browser](0001-navigation-and-adaptive-layout.md), links from feeds and posts open in `WebPageScreen` on Mac (where Safari's view would leave the app), in multi-column layouts beside the feed on iPad and open iPhone Duo (where a Safari sheet would cover both columns), and on any platform whenever at least one web extension is enabled (since Safari's view runs none of the app's extensions).
- **Dedicated launch-cleared persistent data store (`WebPageStorage`)**: Web pages use a dedicated `WKWebsiteDataStore` with a fixed UUID—isolated from the Reddit sign-in store and cleared on every launch. It is intentionally on-disk rather than non-persistent/in-memory (`isPrivate` returns `false`) because WebKit refuses to run web extensions in non-persistent stores. The fixed UUID ensures every launch locates and wipes the previous launch's cookies, storage, and cache.
- **Startup ordering barrier**: `WebPageModel` creation awaits `WebExtensionRuntime.shared.start()`, guaranteeing that a link opened immediately after launch cannot race ahead of previous-launch storage clearing or extension loading.
- **Safe `WKWebView` reparenting across layouts (`PageView`)**:
  - `PageView` waits until its screen has appeared before mounting so a transient screen cannot steal a live `WKWebView` from another screen.
  - `PageView` wraps the `WKWebView` in a dedicated container `UIView` rather than returning the `WKWebView` directly as the representable's view, preventing an outgoing layout's teardown from detaching a web view already handed over to a new screen.
  - `updateUIView` attaches the `WKWebView` only when `superview == nil`, preventing a dying screen's update pass from reclaiming it from the new screen.
  - The unloaded branch renders `Color.clear` instead of an empty `Group`, because an empty SwiftUI `Group` never triggers `onAppear`/`task` and the page would never be constructed.
- **Navigation security and `target="_blank"` handling**:
  - External-app URL schemes (such as `mailto:`) are forwarded only for user-activated main-frame clicks; pages cannot launch other apps via redirects, scripts, or subframes.
  - Extension URLs (`safari-web-extension:`) may load in frames, but not as top-level page navigations, because WebKit only loads extension pages in a `WKWebView` created from the extension's own `WKWebViewConfiguration`.
  - `target="_blank"` links load in place because there is no secondary window to host a new `WKWebView`.
- **Chrome, contrast, and safe-area presentation**:
  - `PageView` ignores the bottom safe area because `WKWebView` already insets for the home indicator; staying inside the safe area leaves a black band beneath the page.
  - The navigation bar uses an opaque `.systemBackground` because the bar follows the app's appearance while the page follows its own, which otherwise left unreadable white bar text over light pages in dark mode.
  - The tab bar is hidden only when the web page fills the window (so it does not cover the page's bottom toolbar of back/forward/reload/stop controls), and remains visible beside a feed.
  - `PageToolbar` is compiled out on Mac Catalyst since those controls live in `MacTabToolbar`.

### Web Extensions Runtime, Storage, and Options UI

Implemented in `Sources/HelioKit/models/WebExtensions/WebExtensionRuntime.swift`, `Sources/HelioKit/models/WebExtensions/WebExtensionStore.swift`, and `Sources/HelioKit/views/Settings/views/WebExtensionsPanel.swift`:

- **Launch-only loading and synthetic single-window host (`WebExtensionRuntime`)**: Enabled extensions load once at launch into a shared controller used by `WebPageScreen`. Because WebKit cannot unload an extension at runtime, adding, toggling, or removing extensions takes effect on the next launch. Because WebKit requires a browser window/tab hierarchy to find a page's `WKWebView` and run scripts—and Helio has no browser tabs—each shown web page registers as a tab of one synthetic window.
- **Two-store isolation and stable extension identity (`WebExtensionRuntime`)**:
  - The controller's default data store (accessed by extensions' cookie and data APIs) is `WebPageStorage`, never the app's Reddit auth store.
  - Extensions' own pages (background, settings) use a separate persistent `WKWebsiteDataStore` identified by a fixed `extensionPagesStoreID` UUID so clearing `WebPageStorage` at launch leaves extension configuration intact.
  - Each extension's `context.uniqueIdentifier` is pinned to its persistent `id` so its storage is kept across launches.
- **Safari's URL scheme for extension pages (`WebExtensionRuntime.makeContext`)**: Extension base URLs use `safari-web-extension:` instead of WebKit's default `webkit-extension:`, because extensions recognize Safari by it. Under the default scheme uBlock Origin Lite took Helio for Chrome and added strict-blocking session rules at every start. Session rules don't outlive a launch, so WebKit's saved compiled rule list never matched and was compiled again each launch (about 19 s of CPU and a 580 MB peak, against 2 s and 230 MB when it is reused). The scheme must be registered as a match pattern scheme before a context's base URL can use it. Only the scheme changes: the host stays the random one WebKit picks per launch, so a page that sees an extension URL can't use it to recognize the user later. WebKit moves the extension's stored data to the new origin.
- **Up-front permission grants (`WebExtensionRuntime`)**: User-added extensions are granted both requested and optional permissions up front because Helio has no runtime permission-prompt UI and extensions such as uBlock Origin Lite need host access across sites to hide page elements (not just block requests).
- **Copied storage, deferred deletion, and atomic list persistence (`WebExtensionStore`)**:
  - No extensions are bundled or preinstalled. Each user-added extension is copied into `Application Support/Helio/WebExtensions` (explicitly scoped under the app's own subfolder because `Application Support` is shared across apps on macOS) so it does not depend on the original folder remaining in place, with the manifest list stored beside the copies.
  - `remove(_:)` only removes the entry from the list; folder deletion is deferred until the next launch because WebKit keeps already-loaded extensions running and reading their files for the rest of the session.
  - Orphaned extension folders are pruned at launch only when the manifest list decoded successfully, preventing accidental deletion if the list file is unreadable.
  - List updates are written atomically before mutating in-memory state so a failed write cannot diverge from what the next launch will load.
  - Whenever any extension is enabled, link routing prefers `WebPageScreen` over Safari's view so extensions actually execute.
- **Extension options pages (`WebExtensionsPanel`)**: `OptionsPage` presents an extension's settings page using the extension's own `WKWebViewConfiguration` (providing its own origin, storage, and WebExtension APIs) and attaches a `WKUIDelegate` so JavaScript `confirm()`/`alert()` dialogs (such as reset confirmations) function.

### Mac Sparkle Updater Bridge

Implemented in `Sources/HelioKit/globals/MacUpdater.swift` (bridging to `Sources/HelioMacUpdater`, built by the `HelioMacUpdater` bundle target in `App/Helio.xcodeproj`):

- **AppKit plugin loaded via Objective-C runtime**: Sparkle requires AppKit, which a Mac Catalyst app cannot link. `HelioMacUpdater.bundle` wraps Sparkle as a macOS plugin loaded at runtime.
- **Shared `@objc` protocol**: `HelioMacUpdaterInterface` declares `HelioMacUpdating`, which both the plugin and `MacUpdater` compile, so a mismatch is a build error instead of a missing selector. The Objective-C runtime matches the two copies by name. Only the principal class name is still a string, and `repo-check` compares it with the project file.
- **Opt-in privacy and EdDSA trust requirement**: Update checks contact only `appcast.xml` on GitHub Pages and download updates from GitHub Releases, and only once the user opts in (Sparkle asks on the second launch; Settings can disable checks). If the plugin bundle or EdDSA public key is missing, `updater` stays `nil` and all update UI (menu item and setting) is hidden, because Sparkle requires the EdDSA key to trust ad-hoc signed Mac builds.
- **Homebrew cask in our own tap**: Install it by its full name, `sozercan/repo/helio`, because Homebrew's own `helio` cask is a music app. `homebrew.yml` writes the cask to `sozercan/homebrew-repo` after a release and can be run by hand, because a published release and its tag are immutable and can't be re-run to fix the cask. The cask sets `auto_updates`, as Sparkle updates the app in place, and clears the quarantine flag, as the build isn't notarized.
- **Window-ordered startup and `UserDefaults` sync**:
  - `start()` runs once, only after the first window is visible, so Sparkle's initial permission prompt does not appear behind the main window.
  - `checksAutomatically` is re-read on `UserDefaults.didChangeNotification` because Sparkle's own permission prompt mutates the default outside Helio's UI. The `NotificationCenter` observer is intentionally never removed because `MacUpdater.shared` lives for the lifetime of the process.

### Mac Keychain Service

Implemented in `Sources/HelioKit/models/Credentials/CredentialStore.swift`, `Sources/HelioKeychainService` and `App/HelioKeychainService`:

- **Why a separate process**: A Mac Catalyst process always uses the data protection keychain, which needs a provisioned `keychain-access-groups` entitlement. The release build has no provisioning profile (a free account's profiles expire after 7 days and only run on registered Macs), so every keychain call fails with `errSecMissingEntitlement` (-34018). The keychain is chosen by the calling process's platform, so a native macOS plugin loaded into the app (like `HelioMacUpdater`) gets the same error, while a separate native macOS process uses the login keychain.
- **Fallback only**: At launch `CredentialStores.live` probes the keychain with a throwaway item. Only when that returns -34018 does `RedditCredentialsManager` store accounts through the service; iOS, provisioned Mac builds and the perf harness keep the normal keychain path.
- **XPC service rather than a helper executable**: launchd lets only the app that contains an XPC service connect to it, so other running apps can't ask Helio's copy for the session cookies. A helper launched over a pipe would have to verify its caller. `NSXPCConnection(serviceName:)` is marked unavailable in Mac Catalyst, but the class implements it, so `MacKeychainServiceConnection` calls `initWithServiceName:` through the Objective-C runtime.
- **The service checks its client's signature**: Another app could embed an unchanged copy of the signed service, which the keychain item trusts, and read the cookies through it. So the service sets a code signing requirement on each connection: the client must be signed with a certificate from the service's own team. Only the certificate's owner can sign such an app, so a copy inside anyone else's app refuses every message. The requirement comes from the service's own signature rather than the folder it sits in, which an attacker arranges. If that signature can't be read, the service refuses every connection. An ad-hoc service has no team and accepts any client, so only certificate-signed builds get this check. The item trusts every certificate-signed copy of the service ever released, so none may ship without the check or the hardened runtime; the first such release carries both.
- **Hardened runtime on certificate-signed releases**: Without it, another process could launch Helio or the service with `DYLD_INSERT_LIBRARIES` and run its own code under their signature, passing both the client check and the keychain item's access list. `release.yml` signs with `--options runtime` whenever it uses the certificate. Library validation then admits only Apple's code and code signed by the same team, which the nested Sparkle framework and updater plugin are, since `--deep` signs them too. The hardened runtime blocks the Photos library without an entitlement, so the outer app is then signed again with `.github/mac-release.entitlements`, which grants only that, for saving media; nested code keeps no entitlements.
- **`JoinExistingSession`**: Without it, launchd starts the service in a new security session that can't use the login keychain, and every call fails with `errSecInteractionNotAllowed`.
- **One item, written only on change**: All accounts are one JSON item, so macOS asks at most once when it asks at all, and `HelperCredentialStore` skips writes when the accounts haven't changed, since token refreshes sync often. Credentials are encoded with sorted keys so an unchanged account encodes the same way in every launch.
- **An unreadable item is never overwritten**: When the service can't read the item (the user cancels the password prompt, or the service fails), `HelperCredentialStore` refuses to replace it for the rest of that launch, and `cleanCredentialOrphanEntities` skips deleting cached subscriptions and multis, since the accounts look missing only because they couldn't be read. Relaunching reads the item again; an account added during a launch whose read failed isn't saved. A damaged item that reads but doesn't decode is replaced by the next save, since nothing in it can be recovered.
- **Signing**: The item's access list trusts the service's designated requirement. Release builds are signed with the free Apple Development certificate, whose requirement names the bundle identifier and the certificate's common name. Both stay the same across builds and the yearly certificate renewal, so updates read the item without a prompt, while other apps, even ones signed with the same certificate, get a password prompt. An ad-hoc signature's requirement is its code hash, so an ad-hoc build asks after every update.

## Consequences

- Mac Catalyst gains stable window toolbar geometry, column-aligned actions, and modal-safe enablement without private framework linking (aside from the KVC `controlRepresentation` hint on the toolbar item group).
- In-app browsing supports user-installed web extensions while keeping site data isolated from Reddit sign-in state and wiped on every launch.
- Extension changes need an app relaunch by WebKit design, so Settings asks for one while the enabled extensions differ from the loaded ones (`WebExtensionRuntime.needsRelaunch`). The set to load is fixed when loading starts, so an extension turned off meanwhile is still counted as loaded.
- The Mac release build keeps its Reddit sign-in across launches and updates without a paid developer account. Releases must keep being signed with an Apple Development certificate of the same name, or Mac users are asked for their keychain password after that update. Settings and search hide "Sync credentials" when the service stores accounts in the local login keychain. Provisioned builds using the regular keychain retain the option.
