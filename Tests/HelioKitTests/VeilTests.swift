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

  private func elements(under root: NSObject) -> [Element] {
    if root.isAccessibilityElement {
      return [Element(label: root.accessibilityLabel ?? "", isButton: root.accessibilityTraits.contains(.button), activate: root.accessibilityActivate)]
    }
    let children = root.accessibilityElements?.compactMap { $0 as? NSObject } ?? (root as? UIView)?.subviews ?? []
    return children.flatMap(elements)
  }

  @Test func voiceOverReachesTheMediaOnlyAfterUncoveringIt() async throws {
    let host = UIHostingController(rootView: Text("Placeholder photo").accessibilityElement(children: .ignore).accessibilityLabel("Placeholder photo").veiled(.spoiler))
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
    window.rootViewController = host
    window.isHidden = false
    host.view.layoutIfNeeded()
    let covered = elements(under: host.view)
    #expect(covered.map(\.label) == ["Spoiler"])
    let cover = try #require(covered.first)
    #expect(cover.isButton)
    #expect(cover.activate())
    let deadline = ContinuousClock.now + .seconds(5)
    while elements(under: host.view).map(\.label) != ["Placeholder photo"], ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect(elements(under: host.view).map(\.label) == ["Placeholder photo"])
  }
}
