import CoreData
import SwiftUI
import Testing
@testable import HelioKit

@MainActor
struct SubscribeButtonTests {
  private struct Screen: View {
    var sub: Subreddit

    var body: some View {
      SubscribeButton(subreddit: sub, isSmall: true)
    }
  }

  private struct FavoriteProbe: View {
    @FetchRequest private var subs: FetchedResults<CachedSub>
    let fullname: String?
    let account: UUID
    let seen: Seen

    init(fullname: String?, account: UUID, seen: Seen) {
      _subs = CachedSub.rows(fullname: fullname)
      self.fullname = fullname
      self.account = account
      self.seen = seen
    }

    var body: some View {
      seen.rows = subs.count
      seen.membership = subs.membership(fullname: fullname, credentialID: account)
      return Color.clear
    }
  }

  private final class Seen {
    var rows = -1
    var membership = Membership()
  }

  private let fixtures = AccountListSyncAuthorizationTests()
  private let accounts: [RedditCredential]
  private let lists: [AccountListPersistence]
  private let view: NSManagedObjectContext
  private let window: UIWindow
  private let host = UIHostingController(rootView: AnyView(EmptyView()))

  init() throws {
    let accounts = [fixtures.credential("placeholder-first"), fixtures.credential("placeholder-second")]
    let context = try fixtures.context()
    let manager = RedditCredentialsManager(credentials: accounts)
    self.accounts = accounts
    lists = try accounts.map { try #require(AccountListPersistence(account: $0, credentialsManager: manager, context: context)) }
    view = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
    view.persistentStoreCoordinator = context.persistentStoreCoordinator
    view.automaticallyMergesChangesFromParent = true
    #if targetEnvironment(macCatalyst)
      let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
      window = UIWindow(windowScene: scene)
    #else
      window = UIWindow()
    #endif
    window.frame = CGRect(x: 0, y: 0, width: 340, height: 420)
    window.rootViewController = host
    window.isHidden = false
  }

  private func show(_ content: some View, account: Int = 0) {
    host.rootView = AnyView(content.environment(\.managedObjectContext, view).environment(\.screenAccount, ScreenAccount(accounts[account])))
    window.layoutIfNeeded()
  }

  private func eventually(_ condition: () -> Bool) async throws -> Bool {
    let deadline = ContinuousClock.now + .seconds(10)
    while ContinuousClock.now < deadline {
      if condition() {
        return true
      }
      try await Task.sleep(for: .milliseconds(20))
    }
    return condition()
  }

  private func shows(subscribed: Bool) async throws -> Bool {
    try await eventually {
      let width = host.sizeThatFits(in: CGSize(width: 1000, height: 1000)).width
      let checkmark = 50.0 ..< 65, subscribeLabel = 75.0 ..< 200
      return (subscribed ? checkmark : subscribeLabel).contains(width)
    }
  }

  #if targetEnvironment(macCatalyst)
    nonisolated static let hasWindows = Bundle.main.bundleURL.pathExtension == "app"
  #else
    nonisolated static let hasWindows = true
  #endif

  @Test(.enabled(if: hasWindows, "Catalyst needs an application host to create a UIWindow"))
  func theButtonFollowsSubscribingSyncsAndADifferentSubredditOrAccount() async throws {
    defer { window.isHidden = true }
    let apple = try fixtures.subreddit("apple"), mac = try fixtures.subreddit("mac")
    let sub = Subreddit(data: apple)
    show(Screen(sub: sub))
    #expect(try await shows(subscribed: false))
    #expect(await lists[0].setSubscription(true, subreddit: apple))
    #expect(try await shows(subscribed: true))
    #expect(await lists[0].setSubscription(false, subreddit: apple))
    #expect(try await shows(subscribed: false))
    #expect(await lists[0].replaceSubscriptions(with: [apple]))
    #expect(try await shows(subscribed: true))
    #expect(await lists[0].replaceSubscriptions(with: [mac]))
    #expect(try await shows(subscribed: false))

    show(Screen(sub: Subreddit(data: mac)))
    #expect(try await shows(subscribed: true))
    show(Screen(sub: Subreddit(data: mac)), account: 1)
    #expect(try await shows(subscribed: false))
    #expect(await lists[1].setSubscription(true, subreddit: mac))
    #expect(try await shows(subscribed: true))
    #expect(await lists[0].setSubscription(false, subreddit: mac))
    #expect(try await shows(subscribed: true))
    show(Screen(sub: Subreddit(data: mac)))
    #expect(try await shows(subscribed: false))

    #expect(await lists[0].setSubscription(true, subreddit: apple))
    let unloaded = Subreddit(name: "apple")
    show(Screen(sub: unloaded))
    unloaded.data = apple
    #expect(try await shows(subscribed: true))
    unloaded.data = mac
    #expect(try await shows(subscribed: false))
  }

  @Test(.enabled(if: hasWindows, "Catalyst needs an application host to create a UIWindow"))
  func theButtonLoadsOnlyItsOwnSubreddit() async throws {
    defer { window.isHidden = true }
    let subs = try (0 ..< 50).map { try fixtures.subreddit("sub\($0)") }
    #expect(await lists[0].replaceSubscriptions(with: subs))
    show(Screen(sub: Subreddit(data: subs[7])))
    #expect(try await shows(subscribed: true))
    #expect(view.registeredObjects.count == 1)
  }

  @Test(.enabled(if: hasWindows, "Catalyst needs an application host to create a UIWindow"))
  func savedRowsFollowFavoritesAndMatchNothingWithoutAnID() async throws {
    defer { window.isHidden = true }
    let member = try fixtures.subreddit("member", subscribed: false, favorited: true)
    var multi = try #require(fixtures.multis([("kept", "Kept")]).first?.data)
    multi.subreddits = [MultiSub(name: "member", data: member)]
    #expect(await lists[0].replaceMultis(with: [multi]))
    let seen = Seen(), account = accounts[0].id
    show(FavoriteProbe(fullname: member.name, account: account, seen: seen))
    #expect(try await eventually { seen.rows == 1 })
    #expect(seen.membership == Membership())
    #expect(await lists[0].setSubscription(true, subreddit: member))
    #expect(try await eventually { seen.membership == Membership(subscribed: true, favorite: true) })
    #expect(await lists[0].setFavorite(false, fullname: member.name))
    #expect(try await eventually { seen.membership == Membership(subscribed: true) })

    let broken = CachedSub(context: view)
    broken.user_is_subscriber = true
    broken.helioCredentialID = account
    try view.save()
    show(FavoriteProbe(fullname: nil, account: account, seen: seen))
    #expect(try await eventually { seen.rows == 0 })
    #expect(seen.membership == Membership())
  }
}
