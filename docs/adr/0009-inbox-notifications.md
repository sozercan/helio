# ADR-0009: Inbox Notifications Without a Push Server

Status: Accepted

## Context

Reddit clients usually deliver inbox notifications through their own push server, which holds each user's Reddit tokens and polls on their behalf. Helio has no app-level backend, and sending Reddit tokens to one would break its privacy promise. Reddit's OAuth API has no push channel of its own.

## Decisions

- **On-device polling only** (`Sources/HelioKit/models/Notifications/InboxNotifier.swift`): Notifications come from Helio itself checking `/message/unread.json` for every signed-in account and posting local `UNNotificationRequest`s. Nothing leaves the device except those Reddit requests.
- **Off by default, opt-in from Settings › Behavior** (`Sources/HelioKit/views/Settings/views/InboxNotificationsSection.swift`): Turning it on asks for notification permission. It then records the messages already unread without announcing them, so the first check doesn't flood the user with old mail.
- **iOS uses `BGAppRefreshTask`** with the `$(PRODUCT_BUNDLE_IDENTIFIER).inbox-refresh` identifier in `Info.plist`. The task is registered in `AppDelegate`, scheduled again after each run and whenever the app goes to the background, and asks for no earlier than 15 minutes; iOS decides the real cadence. Mac Catalyst has no background app refresh, so the Mac polls every 5 minutes while Helio is running and announces only when it isn't frontmost.
- **Checks never mark messages read**: they pass `mark=false`, so the Unread folder and Reddit's own unread state are unchanged.
- **Duplicate suppression**: the fullnames already announced are kept in `InboxNotificationDefSettings.notifiedIDs`, capped at the most recent 300.
- **Notification taps** select the account the message belongs to and open the Inbox tab. The app badge shows the total unread count across accounts from the last check.
- **Request cost**: one request per signed-in account per check, only while the feature is on. The perf benchmark never turns it on, so its budget is unaffected.
