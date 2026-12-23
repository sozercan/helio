import Defaults
import SwiftUI

struct InboxNotificationsSection: View {
  @Default(.InboxNotificationDefSettings) private var settings
  @State private var updating = false
  @State private var denied = false

  var body: some View {
    Section {
      Toggle("Inbox notifications", isOn: Binding(get: { settings.enabled }, set: { enabled in
        updating = true
        Task {
          let isOn = await InboxNotifier.shared.setEnabled(enabled)
          denied = enabled && !isOn
          updating = false
        }
      }))
      .settingID(.inboxNotifications)
      .disabled(updating)
    } header: {
      Text("Notifications")
    } footer: {
      if denied {
        Text("Helio isn't allowed to send notifications. Turn them on for Helio in the Settings app.")
      } else {
        #if targetEnvironment(macCatalyst)
          Text("While Helio is open, it checks your Reddit inbox every few minutes and notifies you about new replies, mentions and messages. It only contacts Reddit.")
        #else
          Text("Helio checks your Reddit inbox in the background and notifies you about new replies, mentions and messages. iOS decides how often that happens. Helio only contacts Reddit.")
        #endif
      }
    }
  }
}
