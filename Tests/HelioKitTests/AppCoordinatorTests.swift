import Defaults
import Testing
@testable import HelioKit

@Suite(.serialized)
@MainActor
struct AppCoordinatorTests {
  @MainActor
  private final class Screen {
    var hidden: [WindowState] = []
  }

  private let screen = Screen()

  private func makeApp() -> AppCoordinator {
    AppCoordinator { [screen] window in !screen.hidden.contains { $0 === window } }
  }

  private func keepingOnboardingState(_ body: () -> Void) {
    let saved = Defaults[.GeneralDefSettings].onboardingState
    defer { Defaults[.GeneralDefSettings].onboardingState = saved }
    body()
  }

  @Test func onlyOneWindowShowsOnboarding() {
    keepingOnboardingState {
      let app = makeApp()
      let first = WindowState(app: app)
      let second = WindowState(app: app)
      app.windowOpened(first)
      app.windowOpened(second)
      app.showOnboarding(from: first.nav)
      #expect(first.nav.presentingSheet == .onboarding)
      #expect(second.nav.presentingSheet == nil)

      app.showOnboarding(from: second.nav)
      #expect(first.nav.presentingSheet == nil)
      #expect(second.nav.presentingSheet == .onboarding)
    }
  }

  @Test func finishingOnboardingClosesItAndKeepsOtherSheets() {
    keepingOnboardingState {
      let app = makeApp()
      let window = WindowState(app: app)
      app.windowOpened(window)
      app.showOnboarding(from: window.nav)
      window.nav.present(.editingCredential(RedditCredential()))
      app.finishOnboarding()
      #expect(window.nav.presentingSheet != nil)
      window.nav.present(nil)
      #expect(window.nav.presentingSheet == nil)
      #expect(Defaults[.GeneralDefSettings].onboardingState == .dismissed)
    }
  }

  @Test func anotherWindowTakesOverWhenTheHostCloses() {
    keepingOnboardingState {
      let app = makeApp()
      let first = WindowState(app: app)
      let second = WindowState(app: app)
      app.windowOpened(first)
      app.showOnboarding(from: first.nav)
      screen.hidden = WindowState.windows.filter { $0 !== first && $0 !== second }
      app.windowClosed(second)
      #expect(first.nav.presentingSheet == .onboarding)
      screen.hidden.append(first)
      app.windowClosed(first)
      #expect(second.nav.presentingSheet == .onboarding)
    }
  }

  @Test func aHiddenHostGivesWayToTheNextWindow() {
    let app = makeApp()
    let first = WindowState(app: app)
    let second = WindowState(app: app)
    app.windowOpened(first)
    app.windowOpened(second)
    #expect(app.isHost(first))
    screen.hidden = [first]
    app.windowOpened(second)
    #expect(app.isHost(second))
  }
}
