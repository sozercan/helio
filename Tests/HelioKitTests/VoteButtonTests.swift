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

  @Test func feedVotesShowTheScoreWithoutMovingTheButtons() throws {
    func render(_ score: Score) throws -> UIImage {
      let votes = VotesKit(score: score, ratio: 0.8, likes: nil, id: "abc")
      let cluster = VotesCluster(votesKit: votes, voteAction: { _ in true }, feedStyle: true, showUpVoteRatio: false)
      return try #require(ImageRenderer(content: cluster).uiImage)
    }

    let hidden = try render(.hidden)
    let short = try render(.shown(1))
    let thousands = try render(.shown(24800))
    #expect(short.size.height >= VoteButton.hitSize)
    #expect(short.size.width > 2 * VoteButton.hitSize)
    #expect(short.size == thousands.size)
    #expect(short.size == hidden.size)
    #expect(short.pngData() != thousands.pngData())
    #expect(short.pngData() != hidden.pngData())
  }

  @Test(arguments: [true, false])
  func feedButtonsRenderNoGlass(active: Bool) async throws {
    #expect(try await Self.glassLayers(active: active, onGlass: false) == 0)
  }

  @Test func activeButtonsOnGlassRenderGlass() async throws {
    #expect(try await Self.glassLayers(active: true, onGlass: true) > 0)
  }
}
