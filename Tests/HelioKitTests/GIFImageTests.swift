import ImageIO
import SwiftUI
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import HelioKit

private func makeGIF(_ colors: [UIColor]) throws -> Data {
  let data = NSMutableData()
  let destination = try #require(CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, colors.count, nil))
  for color in colors {
    let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image {
      color.setFill()
      $0.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
    }
    let delay = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: 0.05, kCGImagePropertyGIFDelayTime: 0.05]]
    try CGImageDestinationAddImage(destination, #require(image.cgImage), delay as CFDictionary)
  }
  try #require(CGImageDestinationFinalize(destination))
  return data as Data
}

@MainActor
struct GIFImageTests {
  private let window: UIWindow
  private let gif: Data

  init() throws {
    #if targetEnvironment(macCatalyst)
      window = try UIWindow(windowScene: #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
    #else
      window = UIWindow()
    #endif
    window.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
    gif = try makeGIF([.red, .green, .blue])
  }

  private func find(in view: UIView) -> OnScreenGIFView? {
    view as? OnScreenGIFView ?? view.subviews.lazy.compactMap { find(in: $0) }.first
  }

  private func wait(_ condition: () -> Bool) async {
    for _ in 0 ..< 100 where !condition() {
      try? await Task.sleep(for: .milliseconds(50))
    }
  }

  private func post(_ name: Notification.Name) {
    NotificationCenter.default.post(name: name, object: window.windowScene)
  }

  @Test func playsOnlyWhileInAWindow() {
    let view = OnScreenGIFView(frame: .zero)
    view.show(gif)
    #expect(!view.isAnimatingGIF)
    #expect(view.image != nil)

    window.addSubview(view)
    #expect(view.isAnimatingGIF)

    view.removeFromSuperview()
    #expect(!view.isAnimatingGIF)
    #expect(view.image != nil)

    window.addSubview(view)
    #expect(view.isAnimatingGIF)
  }

  @Test(arguments: [UIScene.willEnterForegroundNotification, UIScene.didActivateNotification])
  func stopsInTheBackgroundAndContinuesInTheForeground(foreground: Notification.Name) {
    let view = OnScreenGIFView(frame: .zero)
    window.addSubview(view)
    view.show(gif)
    #expect(view.isAnimatingGIF)

    post(UIScene.didEnterBackgroundNotification)
    #expect(!view.isAnimatingGIF)
    #expect(view.image != nil)

    post(foreground)
    #expect(view.isAnimatingGIF)
  }

  @Test func staysStoppedWhenTheAppReturnsWhileTheGIFIsCovered() {
    let view = OnScreenGIFView(frame: .zero)
    window.addSubview(view)
    view.show(gif)

    view.isCovered = true
    post(UIScene.didEnterBackgroundNotification)
    post(UIScene.willEnterForegroundNotification)
    #expect(!view.isAnimatingGIF)
    view.isCovered = false
    #expect(view.isAnimatingGIF)

    view.removeFromSuperview()
    post(UIScene.didEnterBackgroundNotification)
    post(UIScene.willEnterForegroundNotification)
    #expect(!view.isAnimatingGIF)
    window.addSubview(view)
    #expect(view.isAnimatingGIF)
  }

  @Test func theFullscreenGIFStopsInTheBackgroundToo() throws {
    let view = ScrubbableGIFView(data: gif)
    window.addSubview(view)
    let link = try #require(view.displayLink)
    #expect(!link.isPaused)

    post(UIScene.didEnterBackgroundNotification)
    #expect(link.isPaused)

    post(UIScene.willEnterForegroundNotification)
    #expect(!link.isPaused)
  }

  @Test func stopsBehindTheFullscreenViewerAndPlaysAgainWhenItCloses() async throws {
    let presenter = LightBoxPresenter()
    let page = UIHostingController(rootView: GIFImage(data: gif, size: CGSize(width: 100, height: 100)).environment(\.lightBoxPresenter, presenter))
    window.rootViewController = page
    window.isHidden = false
    window.layoutIfNeeded()
    let view = try #require(find(in: page.view))
    #expect(view.isAnimatingGIF)

    presenter.timeline = LightBoxTimeline(pages: [], start: 0)
    await wait { !view.isAnimatingGIF }
    #expect(!view.isAnimatingGIF)
    #expect(view.image != nil)

    presenter.timeline = nil
    await wait { view.isAnimatingGIF }
    #expect(view.isAnimatingGIF)
  }

  @Test func anUpdateNeitherRestartsNorWakesTheSameGIF() throws {
    let view = OnScreenGIFView(frame: .zero)
    view.show(gif)
    let shown = try #require(view.image)
    view.show(gif)
    #expect(view.image === shown)
    #expect(!view.isAnimatingGIF)
  }

  @Test func aReusedViewShowsTheNewGIFAtOnce() throws {
    let view = OnScreenGIFView(frame: .zero)
    window.addSubview(view)
    view.show(gif)
    let shown = try #require(view.image)
    try view.show(makeGIF([.black, .white]))
    #expect(view.image != nil && view.image !== shown)
    #expect(view.isAnimatingGIF)
  }

  @Test func stopsUnderAPushedPageAndPlaysAgainAfterGoingBack() async throws {
    let page = UIHostingController(rootView: GIFImage(data: gif, size: CGSize(width: 100, height: 100)))
    let navigation = UINavigationController(rootViewController: page)
    window.rootViewController = navigation
    window.isHidden = false
    window.layoutIfNeeded()
    let view = try #require(find(in: page.view))
    #expect(view.isAnimatingGIF)

    navigation.pushViewController(UIViewController(), animated: false)
    window.layoutIfNeeded()
    await wait { !view.isAnimatingGIF }
    #expect(!view.isAnimatingGIF)

    navigation.popViewController(animated: false)
    window.layoutIfNeeded()
    await wait { view.isAnimatingGIF }
    #expect(find(in: page.view) === view)
    #expect(view.isAnimatingGIF)
  }
}
