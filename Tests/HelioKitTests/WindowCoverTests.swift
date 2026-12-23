import Testing
import UIKit
@testable import HelioKit

@MainActor
struct WindowCoverTests {
  private final class Presenter: UIViewController {
    var shown: UIViewController?
    override var presentedViewController: UIViewController? {
      shown
    }
  }

  private let window = WindowState()
  private var commands: CommandWindow {
    CommandWindow(window)
  }

  init() {
    window.nav[.posts].fullPath = [.feed(Subreddit(name: "apple")), .post(Post(id: "abc123", subreddit: "apple"))]
  }

  private func goBackAndSwitchTab() {
    commands.perform { $0.nav.back() }
    commands.perform { $0.nav.activeTab = .inbox }
  }

  private func expectNothingMoved() {
    goBackAndSwitchTab()
    #expect(window.nav[.posts].fullPath.count == 2)
    #expect(window.nav.activeTab == .posts)
  }

  @Test func commandsRunInAnUncoveredWindow() {
    #expect(commands.read { $0.nav.activeRouter.canGoBack } == true)
    goBackAndSwitchTab()
    #expect(window.nav[.posts].fullPath.count == 1)
    #expect(window.nav.activeTab == .inbox)
  }

  @Test(arguments: [WindowCover.Kind.sheet, .viewer])
  func backAndTabsWaitForAComposerOrTheViewer(kind: WindowCover.Kind) {
    let cover = window.nav.cover.add(kind)
    #expect(commands.read { $0.nav.activeRouter.canGoBack } == nil)
    #expect(window.nav.cover.showsViewer == (kind == .viewer))
    expectNothingMoved()
    window.nav.cover.remove(cover)
    goBackAndSwitchTab()
    #expect(window.nav.activeTab == .inbox)
  }

  @Test func backAndTabsWaitForTheWindowsSheet() {
    window.nav.present(.selectText("text"))
    #expect(commands.read { $0.nav.activeRouter.canGoBack } == nil)
    expectNothingMoved()
  }

  @Test func backAndTabsWaitForAnAlertButNotForSearch() {
    let presenter = Presenter(), uiWindow = UIWindow()
    uiWindow.rootViewController = presenter
    window.nav.window = uiWindow
    presenter.shown = UIAlertController(title: nil, message: nil, preferredStyle: .alert)
    #expect(commands.read { $0.nav.activeRouter.canGoBack } == true)
    expectNothingMoved()
    presenter.shown = UISearchController(searchResultsController: nil)
    goBackAndSwitchTab()
    #expect(window.nav.activeTab == .inbox)
  }

  @Test func anotherWindowsSheetDoesntMatter() {
    WindowState().nav.present(.selectText("text"))
    goBackAndSwitchTab()
    #expect(window.nav.activeTab == .inbox)
  }

  @Test func aMenuActionPickedUnderASheetDoesNothing() {
    var sorted = 0
    let action = commands.action { _ in ScreenAction(id: .sortPosts, title: "Sort", systemImage: "arrow.up", content: .button { sorted += 1 }) }
    action?.perform()
    #expect(sorted == 1)
    _ = window.nav.cover.add(.sheet)
    action?.perform()
    #expect(sorted == 1)
    #expect(commands.action { $0.commandTargets.action(.sortPosts) } == nil)
  }
}
