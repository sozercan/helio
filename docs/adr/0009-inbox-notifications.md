# ADR-0009: Inbox Notifications Without a Push Server

Status: Accepted

## Context

Reddit clients usually deliver inbox notifications through their own push server, which holds each user's Reddit tokens and polls on their behalf. Helio has no app-level backend, and sending Reddit tokens to one would break its privacy promise. Reddit's OAuth API has no push channel of its own.

## Decisions

- **On-device polling only** (`Sources/HelioKit/models/Notifications/InboxNotifier.swift`): Notifications come from Helio itself checking `/message/unread.json` for every signed-in account and posting local `UNNotificationRequest`s. Nothing leaves the device except those Reddit requests.
- **Off by default, opt-in from Settings › Behavior** (`Sources/HelioKit/views/Settings/views/InboxNotificationsSection.swift`): Turning it on asks for notification permission. Each account's first successful check after that is silent: it records the messages already unread without announcing them, so turning it on doesn't flood the user with old mail, even if the first check fails or an account is added later (`baselinedAccounts`).
- **iOS uses `BGAppRefreshTask`** with the `$(PRODUCT_BUNDLE_IDENTIFIER).inbox-refresh` identifier in `Info.plist`. The task is registered in `AppDelegate`, scheduled again after each run and whenever the app goes to the background, and asks for no earlier than 15 minutes; iOS decides the real cadence. Mac Catalyst has no background app refresh, so the Mac polls every 5 minutes while Helio is running and announces only when it isn't frontmost.
- **Checks never mark messages read**: they pass `mark=false`, so the Unread folder and Reddit's own unread state are unchanged.
- **Duplicate suppression**: announced messages are kept in `InboxNotificationDefSettings.notifiedIDs`, which always keeps every message that is still unread plus the most recent 300 others. Each key is `account:fullname`, because one comment can mention several signed-in accounts. A message is recorded only after its notification is scheduled, so one that fails to schedule is tried again on the next check.
- **Complete pages only**: a page with children that failed to decode counts as a failed load for that account, so it can't settle the account's baseline or the badge from partial data.
- **One check at a time**: checks run one at a time. A check requested while one is running is merged into a single follow-up, so a slower, older check can't overwrite a newer result. Each account is rechecked as still signed in before its results count.
- **No banners while Helio is frontmost**: notifications that arrive while the app is active go only to Notification Center.
- **Cancellation**: turning the feature off, or on again, invalidates any check in flight, so an old check can't post notifications or reset the badge afterwards. A check that couldn't load every account leaves the badge alone instead of treating the missing accounts as empty.
- **Notification taps** select the account the message belongs to and open the Inbox tab. The app badge shows the total unread count across accounts from the last check, lowered right away when mail is read in the app (opening the Inbox, reading or marking a message, Mark All Read) from per-account counts the check keeps, so it doesn't wait for the next check.
- **Request cost**: per signed-in account per check, one request for each 100 unread messages, up to 5 pages; only while the feature is on. The perf benchmark never turns it on, so its budget is unaffected.
- **Mark All Read** (`Sources/HelioKit/views/Inbox.swift`, `Sources/HelioKit/models/RedditAPI/message/readMessage.swift`): Reddit answers `read_all_messages` with 202 and may finish a moment later, so an empty body counts as success. Inbox rows clear `new` from an `InboxReadAll` signal in the environment when they appear, so rows built later (scrolled into view) clear too. The signal applies only to messages fetched before it, for the account that sent it; rows fetched afterwards trust Reddit's state, and a row marked unread afterwards stays unread because it already applied that generation. An inbox check that ran across an in-app read doesn't publish its counts (they may predate the read); it queues a follow-up check instead.
