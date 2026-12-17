import CoreSpotlight
import Defaults
import SpriteKit
import SwiftUI

struct Tabber: View {
  var redditCredentialsManager = RedditCredentialsManager.shared
  let window: WindowState
  private var nav: Nav {
    window.nav
  }

  @Environment(\.useTheme) private var currentTheme
  @State private var accountAvatar = AccountTabAvatar()
  @Default(.GeneralDefSettings) private var generalDefSettings
  @Default(.indexSubredditsInSpotlight) private var indexInSpotlight
  #if targetEnvironment(macCatalyst)
    @State private var macTabToolbar: MacTabToolbar
  #endif

  init(theme: HelioTheme, window: WindowState) {
    self.window = window
    #if targetEnvironment(macCatalyst)
      _macTabToolbar = State(initialValue: MacTabToolbar(nav: window.nav, targets: window.commandTargets))
    #endif
    Tabber.updateTabAndNavBar(tabTheme: theme.general.tabBarBG, navTheme: theme.general.navPanelBG)
  }

  static func updateTabAndNavBar(tabTheme: ThemeForegroundBG, navTheme: ThemeForegroundBG) {
    if !navTheme.blurry {
      let navAppearance = UINavigationBarAppearance()
      navAppearance.configureWithOpaqueBackground()
      navAppearance.backgroundColor = UIColor(navTheme.color())
      UINavigationBar.appearance().standardAppearance = navAppearance
    }
    if !tabTheme.blurry {
      let tabAppearance = UITabBarAppearance()
      tabAppearance.configureWithOpaqueBackground()
      tabAppearance.backgroundColor = UIColor(tabTheme.color())
      UITabBar.appearance().standardAppearance = tabAppearance
    }
  }

  @Environment(\.scenePhase) private var scenePhase

  private var unreadCount: Int {
    RedditCredentialsManager.profile.unreadCount
  }

  private var inboxTitle: String {
    unreadCount > 0 ? String(localized: "Inbox (\(unreadCount))") : String(localized: "Inbox")
  }

  private var meTitle: String {
    RedditCredentialsManager.profile.user?.data?.name ?? String(localized: "Me")
  }

  var body: some View {
    @Bindable var nav = nav
    TabView(selection: $nav.activeTab) {
      Tab("Posts", systemImage: "doc.text.image", value: Nav.TabIdentifier.posts) {
        WithCredentialOnly(credential: redditCredentialsManager.selectedCredential) {
          SubredditsStack(router: nav[.posts])
        }
        .hidesTabBarOnMac()
      }

      Tab("Inbox", systemImage: "bell.fill", value: Nav.TabIdentifier.inbox) {
        WithCredentialOnly(credential: redditCredentialsManager.selectedCredential) {
          Inbox(router: nav[.inbox])
        }
        .columnContentWidth()
        .hidesTabBarOnMac()
      }
      .badge(unreadCount)

      Tab(value: Nav.TabIdentifier.me) {
        WithCredentialOnly(credential: redditCredentialsManager.selectedCredential) {
          Me(router: nav[.me])
        }
        .columnContentWidth()
        .hidesTabBarOnMac()
      } label: {
        Label {
          Text(meTitle)
        } icon: {
          if let avatar = accountAvatar.image {
            Image(uiImage: avatar)
          } else {
            Image(systemName: "person.crop.circle.fill")
          }
        }
      }

      Tab("Settings", systemImage: "gearshape.fill", value: Nav.TabIdentifier.settings) {
        Settings(router: nav[.settings])
          .columnContentWidth()
          .hidesTabBarOnMac()
      }

      Tab("Search", systemImage: "magnifyingglass", value: Nav.TabIdentifier.search, role: .search) {
        WithCredentialOnly(credential: redditCredentialsManager.selectedCredential) {
          Search(router: nav[.search])
            .id(redditCredentialsManager.selectedCredential?.authorizationID)
        }
        .columnContentWidth()
        .hidesTabBarOnMac()
      }
    }
    .tabBarMinimizeBehavior(window.metrics.isWide ? .automatic : .onScrollDown)
    .task(id: AccountTabAvatar.currentURL) { await accountAvatar.load(AccountTabAvatar.currentURL) }
    .openFromWebListener()
    .newCredentialListener()
    .themeImportingListener()
    .globalLoaderProvider()
    .refetchMeListener()
    .task(priority: .userInitiated) {
      autoSelectCredentialIfNil()
      checkForOnboardingStatus(nav: nav)
      if RedditCredentialsManager.shared.selectedCredential != nil {
        RedditCredentialsManager.shared.updateMe()
      }
    }
    .task(priority: .utility) {
      if Nav.opensWebPagesInApp || WebExtensionStore.shared.hasEnabledExtensions {
        await WebExtensionRuntime.shared.start()
      }
    }
    .task(priority: .background) {
      cleanCredentialOrphanEntities()
      removeDefaultThemeFromThemes()
    }
    .accentColor(currentTheme.general.accentColor())
    .tint(currentTheme.general.accentColor())
    .alert("Moderation", isPresented: Binding(get: { window.moderation.message != nil }, set: {
      if !$0 {
        window.moderation.message = nil
      }
    })) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(window.moderation.message ?? "")
    }
    .onChange(of: SpotlightOwnerKey(account: generalDefSettings.redditCredentialSelectedID, accounts: redditCredentialsManager.validCredentials.map(\.id), enabled: indexInSpotlight), initial: true) {
      SpotlightSync.shared.observeSubscriptionChanges()
      SpotlightSync.shared.refreshFromStore()
    }
    .onContinueUserActivity(CSSearchableItemActionType) { activity in
      guard let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String, let name = SpotlightIndex.subreddit(from: identifier) else { return }
      nav.navigateTo(.posts, .reddit(.subFeed(Subreddit.named(name))), true)
    }
    .onChange(of: scenePhase) { _, phase in
      switch phase {
      case .active:
        RedditCredentialsManager.profile.reloadIfStale()
        if InboxNotifier.shared.isEnabled {
          Task { await InboxNotifier.shared.checkIfStale() }
        }
      case .background:
        InboxNotifier.shared.scheduleRefresh()
      default:
        break
      }
    }
    #if targetEnvironment(macCatalyst)
    .background(MacTabToolbarInstaller(toolbar: macTabToolbar))
    .onChange(of: nav.activeTab) { _, tab in macTabToolbar.select(tab) }
    .onChange(of: meTitle, initial: true) { _, title in macTabToolbar.setTitle(title, for: .me) }
    .onChange(of: inboxTitle, initial: true) { _, title in macTabToolbar.setTitle(title, for: .inbox) }
    #endif
  }
}

private extension View {
  func hidesTabBarOnMac() -> some View {
    #if targetEnvironment(macCatalyst)
      toolbar(.hidden, for: .tabBar)
        .ignoresSafeArea(.container, edges: .top)
    #else
      self
    #endif
  }
}

private struct SpotlightOwnerKey: Equatable {
  let account: UUID?
  let accounts: [UUID]
  let enabled: Bool
}
