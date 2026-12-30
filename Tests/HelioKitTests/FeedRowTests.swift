import SwiftUI
import Testing
@testable import HelioKit

@MainActor
struct FeedRowTests {
  private func list(in view: UIView) -> UICollectionView? {
    view as? UICollectionView ?? view.subviews.lazy.compactMap { list(in: $0) }.first
  }

  private func post(_ id: String) throws -> RedditEntityType {
    var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    json["id"] = id
    json["name"] = "t3_\(id)"
    json["is_self"] = true
    let data = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
    return .post(Post(data: data, fetchAvatar: false))
  }

  private func theme(divider: LineTypeTheme) -> HelioTheme {
    var theme = defaultTheme
    theme.postLinks.divider.style = divider
    return theme
  }

  #if targetEnvironment(macCatalyst)
    @Test(.enabled(if: Bundle.main.bundleURL.pathExtension == "app", "Catalyst needs an application host to create a UIWindow"), arguments: [LineTypeTheme.fancy, .line, .no])
  #else
    @Test(arguments: [LineTypeTheme.fancy, .line, .no])
  #endif
  func everyFeedEntityIsOneListRow(divider: LineTypeTheme) async throws {
    let credential = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant")
    let posts = try (0 ..< 5).map { try post("row\($0)") }
    let fetch: FeedItemsManager.ItemsFetchFn = { _, _, _, _, _ in .page(posts, nil) }
    let manager = FeedItemsManager(sorting: nil, currentCredential: { credential }, fetchFn: fetch)
    await manager.reload()
    try #require(manager.entities.count == posts.count)
    let state = ScreenState()
    _ = state.keep { manager }

    let feed = RedditListingFeed(title: "Feed", theme: defaultTheme.postLinks.bg, fetch: fetch, state: state)
      .environment(\.useTheme, theme(divider: divider))
    #if targetEnvironment(macCatalyst)
      let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
      let window = UIWindow(windowScene: scene)
    #else
      let window = UIWindow()
    #endif
    window.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
    window.rootViewController = UINavigationController(rootViewController: UIHostingController(rootView: feed))
    window.isHidden = false
    defer { window.isHidden = true }
    window.layoutIfNeeded()

    let rows = try #require(list(in: window))
    let deadline = ContinuousClock.now + .seconds(5)
    while !(0 ..< rows.numberOfSections).contains(where: { rows.numberOfItems(inSection: $0) >= posts.count }), ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect((0 ..< rows.numberOfSections).map { rows.numberOfItems(inSection: $0) }.max() == posts.count)
  }
}
