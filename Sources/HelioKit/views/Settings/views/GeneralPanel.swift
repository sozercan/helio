import Defaults
import SwiftUI

struct GeneralPanel: View {
  @Default(.BehaviorDefSettings) private var behavior
  @Default(.GeneralDefSettings) private var general
  @Default(.indexSubredditsInSpotlight) private var indexSubredditsInSpotlight
  @Environment(\.useTheme) private var theme
  #if targetEnvironment(macCatalyst)
    @Bindable private var macUpdater = MacUpdater.shared
  #endif
  var body: some View {
    List {
      Group {
        Section("App") {
          Toggle("Haptic feedback", isOn: $behavior.haptics)
            .settingID(.hapticFeedback)
          if Biometrics.supportsAppLock {
            Toggle("Lock Helio With \(Biometrics().biometricType())", isOn: $general.useAuth)
              .settingID(.appLock)
          }
        }

        InboxNotificationsSection()

        Section("Links") {
          Toggle(isOn: $behavior.openLinksInDefaultBrowser) {
            Text("Use default browser")
            Text("Some links may open in an installed app.")
          }
          .settingID(.defaultBrowser)
          Toggle("Open YouTube externally", isOn: $behavior.openYoutubeApp)
            .settingID(.openYouTubeExternally)
          WSNavigationLink(.setting(.webExtensions), String(localized: "Web extensions"))
        }

        Section {
          Toggle("Show subscriptions in Spotlight", isOn: $indexSubredditsInSpotlight)
            .onChange(of: indexSubredditsInSpotlight) {
              SpotlightSync.shared.refreshFromStore()
            }
            .settingID(.showSubscriptionsInSpotlight)
        } footer: {
          Text("Lets you find your subscribed subreddits from Spotlight search. The index stays on this device.")
        }

        #if targetEnvironment(macCatalyst)
          if macUpdater.isAvailable {
            Section {
              Toggle("Check for updates automatically", systemImage: "arrow.down.circle", isOn: $macUpdater.automaticallyChecks)
            } header: {
              Text("Updates")
            } footer: {
              Text("Once a day, Helio asks GitHub whether a newer version is out. Helio > Check for Updates… checks now.")
            }
          }
        #endif
      }
      .themedListSection()
    }
    .themedListBG(theme.lists.bg)
    .navigationTitle("General")
    .navigationBarTitleDisplayMode(.inline)
  }
}
