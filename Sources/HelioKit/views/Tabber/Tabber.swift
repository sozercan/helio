import CoreSpotlight
import SwiftUI

struct Tabber: View {
  var redditCredentialsManager = RedditCredentialsManager.shared
  let window: WindowState
  private var nav: Nav {
    window.nav
  }

  @Environment(\.useTheme) private var currentTheme
  @State private var accountAvatar = AccountTabAvatar()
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
          Inbox(window: window)
        }
        .environment(\.navPlace, .tab(.inbox))
        .columnContentWidth()
        .hidesTabBarOnMac()
      }
      .badge(unreadCount)

      Tab(value: Nav.TabIdentifier.me) {
        WithCredentialOnly(credential: redditCredentialsManager.selectedCredential) {
          Me(router: nav[.me])
            .id(redditCredentialsManager.selectedCredential?.authorizationID)
        }
        .environment(\.navPlace, .tab(.me))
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
          .environment(\.navPlace, .tab(.settings))
          .hidesTabBarOnMac()
      }

      Tab("Search", systemImage: "magnifyingglass", value: Nav.TabIdentifier.search, role: .search) {
        WithCredentialOnly(credential: redditCredentialsManager.selectedCredential) {
          DuoTabStack(tab: .search, router: nav[.search]) {
            Search(router: nav[.search])
          }
          .id(redditCredentialsManager.selectedCredential?.authorizationID)
        }
        .environment(\.navPlace, .tab(.search))
        .columnContentWidth()
        .hidesTabBarOnMac()
      }
    }
    .tabBarMinimizeBehavior(window.metrics.isWide ? .automatic : .onScrollDown)
    .task(id: AccountTabAvatar.currentURL) { await accountAvatar.load(AccountTabAvatar.currentURL) }
    .appURLListener()
    .globalLoaderProvider()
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
    .onContinueUserActivity(CSSearchableItemActionType) { activity in
      guard let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String, let name = SpotlightIndex.subreddit(from: identifier) else { return }
      AppLock.shared.whenUnlocked { nav.navigateTo(.posts, .feed(Subreddit(name: name)), true) }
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
