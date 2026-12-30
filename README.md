<div align="center">

<img src="docs/icon.png" alt="Helio app icon" width="112">

# Helio

**A privacy-focused Reddit client for iPhone, iPad and Mac.**

No analytics, no tracking, no ads. Your account talks only to Reddit.

[![Build](https://github.com/sozercan/helio/actions/workflows/build.yml/badge.svg)](https://github.com/sozercan/helio/actions/workflows/build.yml) ![Platforms](https://img.shields.io/badge/platforms-iOS%20·%20iPadOS%20·%20macOS-blue) [![License](https://img.shields.io/github/license/sozercan/helio)](LICENSE.md)

[Install](#install) · [Report a bug](https://github.com/sozercan/helio/issues) · [Contributing](CONTRIBUTING.md)

</div>

<br>

<table>
  <tr>
    <td colspan="3" align="center">
      <img src="docs/screenshots/mac.png" alt="Helio on Mac: subreddits sidebar, Home feed and an open post with comments" width="100%">
      <br><b>Mac</b>
    </td>
  </tr>
  <tr>
    <td align="center" width="41%">
      <img src="docs/screenshots/ipad.png" alt="Helio on iPad in dark mode: subreddits sidebar, Home feed and an open post with comments, tab bar along the top" width="100%">
      <br><b>iPad</b>
    </td>
    <td align="center" width="44%">
      <img src="docs/screenshots/iphone-duo.png" alt="Helio on an unfolded iPhone Duo in landscape and dark mode: Home feed on the left of the hinge, the open post with comments on the right, tab bar along the right edge" width="100%">
      <br><b>iPhone Duo</b>, unfolded
    </td>
    <td align="center" width="15%">
      <img src="docs/screenshots/iphone.png" alt="Helio on iPhone: Home feed" width="100%">
      <br><b>iPhone</b>
    </td>
  </tr>
</table>

<table>
  <tr>
    <td align="center" width="33%">
      <img src="docs/screenshots/iphone-post.png" alt="A post with threaded comments on iPhone, in the Catppuccin theme and dark mode" width="100%">
      <br><b>Comments</b>, in the Catppuccin theme
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/iphone-media.png" alt="A photo open full screen on iPhone, with the post's title above it and vote, comment, save and share buttons below" width="100%">
      <br><b>Full-screen media</b>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/iphone-subreddits.png" alt="The subreddits list on iPhone: Home, Popular, All, Saved and Discover tiles above favorite and subscribed subreddits" width="100%">
      <br><b>Subreddits</b>
    </td>
  </tr>
</table>

## Features

**Reading**
- Feeds for Home, Reddit's For You, Popular, All, Saved, Discover (Reddit's popular communities), your subscriptions and multireddits, with every sort and time range, and a canvas view of large thumbnails.
- Filter posts by keyword, user, domain or flair, hide NSFW posts or spoilers, and hide posts you've read.
- Comments with a jump to new ones since your last visit, find in comments, and on-device Apple Translation for posts and comments.
- Images, galleries, videos and GIFs (including Redgifs and Imgur), full screen with swiping through the feed and scrubbing by dragging sideways.
- Subreddit info and wikis, user profiles, and search with recent and favorite searches.

**Taking part**
- Vote, comment with a formatting bar and preview, and post text, link and image posts.
- Save, hide, report and crosspost posts, block users, and tag users with private notes.
- Inbox with folders, new messages and replies, an unread badge, and notifications for new messages without a push server.
- Moderator tools and a mod queue for subreddits you moderate.
- Several accounts with a quick switcher. Sign in with your Reddit account, or with your own API key if you prefer.

**Every screen size**
- iPad and Mac show the subreddits sidebar, the feed and the open post side by side, and open posts and subreddits in their own windows.
- On an unfolded iPhone Duo, the feed and the post sit on either side of the hinge, with a divider you can drag. In landscape, turn on **Single View** in the feed’s **Filter and view options** menu to open posts full width. Fold it partway and the split moves to the fold: side by side when held like a book, feed above post when standing like a laptop. With two windows side by side, each one gets the single-screen layout.
- On Duo, use **Post Panes → Post and Comments** to read a post or article alongside the discussion. The media viewer can show comments too. In laptop mode it puts playback controls or gallery thumbnails below the fold. Reply with the conversation or a live preview beside the editor and quote a selected passage.
- Pin a discussion while switching communities, swap sides, find the open post in the feed, or expand a pane while flat. Long-press the divider for width presets. **Filter and view options → Layouts by Posture** sets a different feed layout for each posture; **Use Feed Layout** restores the usual per-feed choice.
- Search, Inbox and the mod queue keep their lists open beside the selected result on Duo. Profiles show the bio, karma and section picker on one side and activity on the other. Choose Posts or Comments to switch the activity pane, or open a thread there without leaving the profile.
- Turn on **Browse Communities** in the feed menu or the Subreddits toolbar to keep subscriptions beside the selected feed. Open a post to switch to feed and discussion, then use **Back to Communities** to return. In **Edit Multireddit**, select a member to browse its feed beside the editor.
- Community details stay beside Info, Rules, Wiki or My posts. Settings also follows a horizontal fold. Translate shows the original and translation with separate scrolling and copy controls.
- New posts have a live preview and a Rules tab. Crossposts keep the original beside the destination form, and private message replies can quote a selection or show a live Markdown preview. In laptop mode the editor sits below the fold.
- The Mac app has a native toolbar and menu bar, keyboard shortcuts, and updates itself.

**Making it yours**
- Themes and text size, customizable swipe actions on posts and comments, and full-screen-width back swipe.
- Reddit links open in Helio from Safari with the Helio Everywhere extension, and web extensions you add run in pages opened from links.
- Shortcuts actions, optional Spotlight search for your subreddits, and Home Screen quick actions.
- Works with VoiceOver and larger text, in English, German, French and Italian.

## Privacy

Privacy is the point of Helio, not a setting.

- **No analytics or tracking.** No telemetry and no usage data.
- **No ads.** No advertising SDKs of any kind.
- **No Helio server.** Sign-in and account requests go directly to Reddit. Images, videos and link previews load from the sites that host them.
- **Reading history.** Helio saves the Recently Read list locally. In builds with iCloud support, iCloud may sync which posts and comments you’ve read across your devices.
- **Open source.** Read the code to check all of the above.

## Install

Helio runs on iOS 26, iPadOS 26 and macOS 26 or later. Sign in with your Reddit account inside the app; no API key is needed.

### Sideload a release

Each [release](https://github.com/sozercan/helio/releases) has an unsigned `.ipa` and a Mac `.zip`.

- **iPhone and iPad:** add the source `https://sozercan.github.io/helio/source.json` in [SideStore](https://sidestore.io) or [AltStore](https://altstore.io) to install and get updates, or sideload the `.ipa` with [Sideloadly](https://sideloadly.io). These tools re-sign the app with your Apple ID. With a free account the app has to be refreshed every 7 days, and the Safari extension uses a second app ID. iCloud isn't available to sideloaded apps, so data stays on the device.
- **Mac:** run `brew install --cask sozercan/repo/helio`. Or unzip, move Helio to Applications, then allow it under System Settings › Privacy & Security on first launch; Homebrew handles that step for you. The build isn't notarized. It keeps your Reddit sign-in in your login keychain. After the first install, Helio › Check for Updates… installs new versions.

### Build it yourself

1. Clone the repo and open `App/Helio.xcodeproj` in Xcode.
2. Set your development team and bundle identifier in the project settings.
3. Build and run on your device.

<details>
<summary><b>Using your own Reddit API key</b></summary>

<br>

If you'd rather use an API key you created on Reddit, choose "Use my own API key" when you sign in. Your Reddit app's redirect URI must be `https://sozercan.github.io/helio/auth-success`: Reddit only accepts https redirects for web apps, and that page (served from this repo's `gh-pages` branch) forwards to the app. If your app was created with another redirect URI, change it under "edit" at https://www.reddit.com/prefs/apps.

</details>

## Credits

Helio builds on the [Winston](https://github.com/lo-cafe/winston) app and its community, and its design is inspired by Apollo and Alien Blue.

## License

Helio is free and open source software, licensed under the [GPL-3.0](LICENSE.md).
