import SwiftUI
import Testing
@testable import HelioKit

@MainActor
struct VeilTests {
  private struct Element {
    let label: String
    let isButton: Bool
    let activate: () -> Bool
  }

  private static func elements(under root: NSObject) -> [Element] {
    if root.isAccessibilityElement {
      return [Element(label: root.accessibilityLabel ?? "", isButton: root.accessibilityTraits.contains(.button), activate: root.accessibilityActivate)]
    }
    let children = root.accessibilityElements?.compactMap { $0 as? NSObject } ?? (root as? UIView)?.subviews ?? []
    return children.flatMap(elements)
  }

  private static func show(_ view: some View) -> (window: UIWindow, root: UIView) {
    let host = UIHostingController(rootView: view)
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
    window.rootViewController = host
    window.isHidden = false
    host.view.layoutIfNeeded()
    return (window, host.view)
  }

  private static func simulatorHasAccessibilityOn() -> Bool {
    let shown = show(Text("Placeholder"))
    return withExtendedLifetime(shown.window) { !elements(under: shown.root).isEmpty }
  }

  @Test(.enabled("SwiftUI builds the accessibility tree only while the simulator has accessibility on") { await simulatorHasAccessibilityOn() })
  func voiceOverReachesTheMediaOnlyAfterUncoveringIt() async throws {
    let shown = Self.show(Text("Placeholder photo").accessibilityElement(children: .ignore).accessibilityLabel("Placeholder photo").veiled(.spoiler))
    defer { shown.window.isHidden = true }
    let covered = Self.elements(under: shown.root)
    #expect(covered.map(\.label) == ["Spoiler"])
    let cover = try #require(covered.first)
    #expect(cover.isButton)
    #expect(cover.activate())
    let deadline = ContinuousClock.now + .seconds(5)
    while Self.elements(under: shown.root).map(\.label) != ["Placeholder photo"], ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect(Self.elements(under: shown.root).map(\.label) == ["Placeholder photo"])
  }
}
