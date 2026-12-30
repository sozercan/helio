# AGENTS.md

Helio is a privacy-focused SwiftUI Reddit client for iPhone, iPad and Mac Catalyst (26+). `CLAUDE.md` is a symlink to this file. Lints, `Tools/repo-check` and CI enforce the mechanical rules, and their messages say how to fix a failure; this file holds only what they can't check.

## Commands

```bash
swift build --triple arm64-apple-ios26.0-simulator --sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)"
xcodebuild -scheme HelioKit -destination "$(.github/scripts/simulator-destination.sh)" test
xcodebuild -project App/Helio.xcodeproj -scheme Helio -destination 'generic/platform=iOS Simulator' build
swiftformat . && swiftlint --strict && swift run -q --package-path Tools/repo-check repo-check
```

- Code and tests live in the `HelioKit` package. `App/` is the Xcode shell and owns every resource, which code finds in `Bundle.main`.
- After changing `App/helio-everywhere/src`, run `npm run build` there and commit `dist/`.
- If `simslim` 0.19 or newer is installed, slim any simulator you create for functional or UI tests before its first boot: `simslim on <udid> --no-boot --profile .github/simslim.json` (`simulator-destination.sh` does this for the one it creates). If a system feature is missing on a slim simulator, run `simslim enable <udid> <category>` before treating it as a Helio bug. Keep simulators stock for performance measurements, so results stay comparable, and for tests that need a service this turns off, such as Siri shortcuts or VoiceOver voices. Never run `simslim watch`, which slims every simulator.
- Build with Xcode 27.2; CI also builds Mac Catalyst (`-destination 'generic/platform=macOS,variant=Mac Catalyst' CODE_SIGNING_ALLOWED=NO`).

## Judgment calls

- Privacy is the app's main promise. Its own services are Reddit's OAuth REST API and sign-in only. Content a post points to (media, link previews, embeds) may be fetched only while the user views it, never with account data or identifiers.
- Never put real Reddit secrets, tokens, session cookies, usernames or client ids in code, tests, logs, commits or PR text; use obvious placeholders.
- Build Reddit ids as `ThingID` and send `fullname` to the API. An entity's `id` is only a row key (comments append the kind, `"abct1"`); compare `identity` or `data.id` when matching.
- Code that treats a listing as complete, such as a sync that deletes whatever is missing, must fail when `ListingData.skippedChildren > 0`.
- Every feed fetch ends in a visible state: items, empty, end of feed, or the error row. Load through `FeedItemsManager` (`reload`, `loadMore`, `retry`).
- The window changes size at runtime (iPad multitasking, Mac resizing, folding the iPhone Duo), so layout must follow `WindowMetrics`, not fixed sizes.
- Non-obvious decisions per area live in `docs/adr/`. Read the matching ADR before changing an area, and record new decisions there instead of in code comments.
- Without Reddit credentials only Settings works in the simulator. Say so when a UI change couldn't be checked.
- Changes to networking or feed and comment rendering are held to a Reddit request budget (`Tools/perf`, see its `README.md`); report before/after numbers.

## Review

For non-trivial code changes, run the `autoreview` skill before you commit, push or report the work done, and repeat until it has no accepted findings:

```bash
AUTOREVIEW="${AUTOREVIEW:-$HOME/.agents/skills/autoreview/scripts/autoreview}"
python3 "$AUTOREVIEW" --mode branch --base <PR base> --max-priority P3
```

Use `--mode local` without `--base` for uncommitted work. PRs here are often stacked, so pass the PR's real base, not `main`.

The skill is installed per machine from [`sozercan/skills`](https://github.com/sozercan/skills/tree/main/skills/autoreview); `.agents/skills/autoreview/SKILL.md` is only an entrypoint that says how to install it. Fix the helper there, never in this repository.

## Git

- Conventional Commits with a sign-off (`git commit -s`). The subject describes the user-visible behavior in plain words; the body explains why.
- Don't tag a release unless asked; a `v*` tag publishes one. Read `docs/adr/0006-mac-catalyst-and-updater.md` before touching signing or `release.yml`.
