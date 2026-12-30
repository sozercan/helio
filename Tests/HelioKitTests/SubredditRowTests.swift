import SwiftUI
import Testing
@testable import HelioKit

@MainActor
struct SubredditRowTests {
  private final class BuiltRows {
    var indices = Set<Int>()

    func row(_ index: Int, _ sub: Subreddit, inSidebar: Bool) -> some View {
      indices.insert(index)
      return SubItem(isActive: false, inSidebar: inSidebar, sub: sub, membership: Membership(subscribed: true)) {}
        .tag(index)
    }
  }

  #if targetEnvironment(macCatalyst)
    @Test(.enabled(if: Bundle.main.bundleURL.pathExtension == "app", "Catalyst needs an application host to create a UIWindow"), arguments: [false, true])
  #else
    @Test(arguments: [false, true])
  #endif
  func `a long subscription list builds only the rows near the screen`(inSidebar: Bool) async throws {
    let built = BuiltRows()
    let withoutData = Subreddit(name: "missing")
    let subs = try [withoutData] + (1 ..< 1000).map { index in
      let json = #"{"name": "t5_\#(index)", "id": "\#(index)", "display_name": "sub\#(index)", "url": "/r/sub\#(index)/", "public_description": ""}"#
      return try Subreddit(data: JSONDecoder().decode(SubredditData.self, from: Data(json.utf8)))
    }
    let host = UIHostingController(rootView: List {
      ForEach(subs.indices, id: \.self) { index in
        built.row(index, subs[index], inSidebar: inSidebar)
      }
    })
    #if targetEnvironment(macCatalyst)
      let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
      let window = UIWindow(windowScene: scene)
    #else
      let window = UIWindow()
    #endif
    window.frame = CGRect(x: 0, y: 0, width: 340, height: 420)
    window.rootViewController = host
    window.isHidden = false
    defer { window.isHidden = true }
    window.layoutIfNeeded()
    try await Task.sleep(for: .milliseconds(200))

    #expect(built.indices.contains(0))
    #expect(built.indices.count < 100)
  }
}
