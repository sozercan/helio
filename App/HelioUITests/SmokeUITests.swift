import XCTest

final class SmokeUITests: XCTestCase {
  private var app: XCUIApplication!

  override func setUp() {
    continueAfterFailure = false
    app = XCUIApplication()
    app.launch()
    dismissOnboarding()
  }

  private func dismissOnboarding() {
    let close = app.buttons["xmark.circle.fill"].firstMatch
    if close.waitForExistence(timeout: 5) {
      let hittable = NSPredicate(format: "exists == true AND hittable == true")
      let expectation = XCTNSPredicateExpectation(predicate: hittable, object: close)
      if XCTWaiter.wait(for: [expectation], timeout: 5) == .completed {
        close.tap()
      }
      let confirm = app.alerts.buttons["Yes"]
      if confirm.waitForExistence(timeout: 5) {
        confirm.tap()
      }
    }
    let whatsNew = app.buttons["Continue"]
    if whatsNew.waitForExistence(timeout: 3) {
      whatsNew.tap()
    }
  }

  private func tabButton(_ name: String) -> XCUIElement {
    app.tabBars.buttons[name].exists ? app.tabBars.buttons[name] : app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
  }

  private func openTab(_ name: String) {
    let tab = tabButton(name)
    XCTAssertTrue(tab.waitForExistence(timeout: 5), "\(name) tab missing")
    tab.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
  }

  @discardableResult
  private func scrollTo(_ element: XCUIElement, attempts: Int = 4) -> Bool {
    for _ in 0 ..< attempts where !element.waitForExistence(timeout: 2) {
      app.swipeUp()
    }
    return element.exists
  }

  private func screenshot(_ name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  func testStorageSettingsShowReadHistoryActions() {
    openTab("Settings")
    let storage = app.staticTexts["Data & Storage"].firstMatch
    XCTAssertTrue(scrollTo(storage))
    storage.tap()

    XCTAssertTrue(scrollTo(app.staticTexts["Import Settings"]))
    let clear = app.staticTexts["Clear read history"]
    XCTAssertTrue(scrollTo(clear))
    screenshot("storage-settings")
    clear.tap()
    XCTAssertTrue(app.alerts["Clear read history?"].waitForExistence(timeout: 5))
    app.alerts.buttons["Cancel"].tap()

    openTab("Posts")
    XCTAssertTrue(tabButton("Posts").isSelected)
  }

  func testBackSwipeReturnsFromNestedSettingsToSearch() throws {
    openTab("Settings")
    try XCTSkipIf(app.navigationBars["Appearance"].exists, "Needs a compact window")
    let search = app.searchFields.firstMatch
    XCTAssertTrue(search.waitForExistence(timeout: 5))
    search.tap()
    search.typeText("Themes")
    let result = app.buttons["Themes, Appearance"].firstMatch
    XCTAssertTrue(result.waitForExistence(timeout: 5))
    result.tap()
    XCTAssertTrue(app.navigationBars["Themes"].waitForExistence(timeout: 5))

    let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5))
    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
    edge.press(forDuration: 0.05, thenDragTo: end)
    XCTAssertTrue(app.navigationBars["Appearance"].waitForExistence(timeout: 5))
    edge.press(forDuration: 0.05, thenDragTo: end)
    XCTAssertTrue(result.waitForExistence(timeout: 5))
    XCTAssertEqual(search.value as? String, "Themes")
  }

  func testWideLayoutSurvivesRotation() throws {
    guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("Needs a wide window") }
    openTab("Settings")
    XCTAssertTrue(app.staticTexts["General"].firstMatch.waitForExistence(timeout: 5))
    screenshot("wide-portrait")
    XCUIDevice.shared.orientation = .landscapeLeft
    XCTAssertTrue(app.staticTexts["General"].firstMatch.waitForExistence(timeout: 5))
    screenshot("wide-landscape")
    app.staticTexts["Data & Storage"].firstMatch.tap()
    XCTAssertTrue(scrollTo(app.staticTexts["Import Settings"]))
    screenshot("wide-landscape-storage")
    XCUIDevice.shared.orientation = .portrait
  }
}
