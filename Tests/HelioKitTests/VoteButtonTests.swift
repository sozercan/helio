import SwiftUI
import Testing
@testable import HelioKit

@MainActor
#if targetEnvironment(macCatalyst)
  @Suite(.enabled(if: Bundle.main.bundleURL.pathExtension == "app", "Catalyst needs an application host to create a UIWindow"))
#endif
struct VoteButtonTests {
  private static func glassLayers(in layer: CALayer) -> Int {
    let own = NSStringFromClass(type(of: layer)) == "CABackdropLayer" ? 1 : 0
    return own + (layer.sublayers ?? []).map(glassLayers).reduce(0, +)
  }

  private static func glassLayers(active: Bool, onGlass: Bool) async throws -> Int {
    let button = VoteButton(active: active, color: .upvote, image: "arrow.up", label: "Upvote") {}
    let host = UIHostingController(rootView: button.environment(\.glassVoteButtons, onGlass))
    #if targetEnvironment(macCatalyst)
      let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
      let window = UIWindow(windowScene: scene)
    #else
      let window = UIWindow()
    #endif
    window.frame = CGRect(x: 0, y: 0, width: 200, height: 200)
    window.rootViewController = host
    window.isHidden = false
    defer { window.isHidden = true }
    window.layoutIfNeeded()
    try await Task.sleep(for: .milliseconds(200))
    window.layoutIfNeeded()
    return glassLayers(in: host.view.layer)
  }

  @Test(arguments: [true, false])
  func feedButtonsRenderNoGlass(active: Bool) async throws {
    #expect(try await Self.glassLayers(active: active, onGlass: false) == 0)
  }

  @Test func activeButtonsOnGlassRenderGlass() async throws {
    #expect(try await Self.glassLayers(active: true, onGlass: true) > 0)
  }
}
