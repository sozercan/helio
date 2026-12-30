import SwiftUI
import Testing
@testable import HelioKit

@MainActor
@Observable
private final class Rows {
  var ids = Array(0 ..< 80)
  var height: CGFloat = 100
  var heights: [Int: CGFloat] = [:]
  var redraws = 0
  @ObservationIgnored var passed: [Int] = []
}

enum FeedChange: CaseIterable {
  case hideTallRow, hideRowUnderTheLine, hideEveryVisibleRow, hideHalf, hideAllButOne, insertAbove, shrink, grow

  @MainActor
  fileprivate func apply(to rows: Rows, visible: [Int]) {
    switch self {
    case .hideTallRow: rows.ids.removeAll { $0 == visible[1] }
    case .hideRowUnderTheLine: rows.ids.removeAll { $0 == visible[0] }
    case .hideEveryVisibleRow: rows.ids.removeAll { visible.contains($0) }
    case .hideHalf: rows.ids.removeAll { $0.isMultiple(of: 2) }
    case .hideAllButOne: rows.ids.removeAll { visible.dropLast().contains($0) }
    case .insertAbove: rows.ids.insert(contentsOf: 100 ..< 105, at: 0)
    case .shrink: rows.heights = rows.heights.merging(visible.map { ($0, 20) }) { $1 }
    case .grow: rows.heights = rows.heights.merging(visible.map { ($0, 600) }) { $1 }
    }
  }
}

struct ChangeWhileScrolling: CustomTestStringConvertible {
  enum Moment: CaseIterable {
    case beforeScroll, afterScroll, afterLayout
  }

  let change: FeedChange
  let moment: Moment
  let step: CGFloat
  let coasts: Bool
  let isAnimated: Bool

  var testDescription: String {
    "\(change) \(moment) by \(step)\(coasts ? " coasting" : "")\(isAnimated ? " animated" : "")"
  }

  static var allCases: [Self] {
    FeedChange.allCases.flatMap { change in
      Moment.allCases.flatMap { moment in
        [
          Self(change: change, moment: moment, step: 10, coasts: true, isAnimated: true),
          Self(change: change, moment: moment, step: 60, coasts: false, isAnimated: false),
        ]
      }
    }
  }
}

private struct RowList: View {
  let rows: Rows

  var body: some View {
    NavigationStack {
      List {
        ForEach(rows.ids, id: \.self) { id in
          VStack(spacing: 0) {
            Color.blue
              .opacity(rows.redraws.isMultiple(of: 2) ? 1 : 0.5)
              .frame(height: rows.heights[id] ?? rows.height)
              .onScrolledPast { rows.passed.append(id) }
            Color.red.frame(height: 1)
          }
          .listRowInsets(EdgeInsets())
        }
      }
      .searchable(text: .constant(""), placement: .navigationBarDrawer(displayMode: .automatic))
      .listStyle(.plain)
      .environment(\.defaultMinListRowHeight, 1)
      .tracksRowsScrolledPast()
      .navigationTitle("Rows")
      .navigationBarTitleDisplayMode(.inline)
    }
  }
}

@MainActor
#if targetEnvironment(macCatalyst)
  @Suite(.enabled(if: Bundle.main.bundleURL.pathExtension == "app", "Catalyst needs an application host to create a UIWindow"))
#endif
struct ScrolledPastTests {
  private let rows = Rows()
  private let window: UIWindow

  init() throws {
    #if targetEnvironment(macCatalyst)
      window = try UIWindow(windowScene: #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
    #else
      window = UIWindow()
    #endif
    window.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
    window.rootViewController = UIHostingController(rootView: RowList(rows: rows))
    window.isHidden = false
  }

  private func find(in view: UIView) -> UICollectionView? {
    view as? UICollectionView ?? view.subviews.lazy.compactMap { find(in: $0) }.first
  }

  private func list() async throws -> UICollectionView {
    let deadline = ContinuousClock.now + .seconds(5)
    while ContinuousClock.now < deadline {
      if let list = find(in: window), !list.visibleCells.isEmpty {
        return list
      }
      try await settle()
    }
    return try #require(find(in: window))
  }

  private func settle() async throws {
    try await Task.sleep(for: .milliseconds(300))
  }

  @discardableResult
  private func drag(_ list: UICollectionView, by step: CGFloat, frames: Int, thenCoast: Bool = false, lift: Bool = true, redraw: ChangeWhileScrolling.Moment? = nil) async throws -> Set<Int> {
    var seen = visible(list)
    list.delegate?.scrollViewWillBeginDragging?(list)
    for frame in 0 ..< frames {
      if thenCoast, frame == frames / 2 {
        list.delegate?.scrollViewDidEndDragging?(list, willDecelerate: true)
        list.delegate?.scrollViewWillBeginDecelerating?(list)
      }
      if redraw == .beforeScroll {
        rows.redraws += 1
      }
      list.contentOffset.y += step
      if redraw == .afterScroll {
        rows.redraws += 1
      }
      window.layoutIfNeeded()
      if redraw == .afterLayout {
        rows.redraws += 1
      }
      try await Task.sleep(for: .milliseconds(16))
      seen.formUnion(visible(list))
    }
    if thenCoast {
      list.delegate?.scrollViewDidEndDecelerating?(list)
    } else if lift {
      list.delegate?.scrollViewDidEndDragging?(list, willDecelerate: false)
    }
    try await settle()
    return seen
  }

  private func visible(_ list: UICollectionView) -> Set<Int> {
    Set(list.indexPathsForVisibleItems.map { rows.ids[$0.item] })
  }

  private func rowsAbove(_ list: UICollectionView) -> [Int] {
    let top = list.contentOffset.y + list.adjustedContentInset.top
    return rows.ids.indices.filter { CGFloat($0) * (rows.height + 1) + rows.height <= top }.map { rows.ids[$0] }
  }

  @Test(arguments: [2, 6, 47, 90, 150, 400] as [CGFloat], [false, true])
  func everyRowAboveTheVisibleTopIsPassedOnce(step: CGFloat, thenCoast: Bool) async throws {
    let list = try await list()
    #expect(list.adjustedContentInset.top > 0)
    try await drag(list, by: step, frames: max(6, Int(1000 / step)), thenCoast: thenCoast)
    #expect(rowsAbove(list).count > 5)
    #expect(rows.passed.sorted() == rowsAbove(list))
  }

  @Test(arguments: [6, 47, 150, 400] as [CGFloat], ChangeWhileScrolling.Moment.allCases)
  func redrawnRowsAreStillPassed(step: CGFloat, moment: ChangeWhileScrolling.Moment) async throws {
    let list = try await list()
    try await drag(list, by: step, frames: max(6, Int(1000 / step)), thenCoast: true, redraw: moment)
    #expect(rowsAbove(list).count > 5)
    #expect(rows.passed.sorted() == rowsAbove(list))
  }

  @Test(arguments: [false, true], [FeedChange.shrink, .hideRowUnderTheLine, .hideAllButOne])
  func rowsMovedRightAfterScrollingStopsAreNotPassed(coasts: Bool, change: FeedChange) async throws {
    let list = try await list()
    for redraws in [false, true] {
      for settles in [false, true] {
        list.delegate?.scrollViewWillBeginDragging?(list)
        if coasts {
          list.delegate?.scrollViewDidEndDragging?(list, willDecelerate: true)
          list.delegate?.scrollViewWillBeginDecelerating?(list)
        }
        for _ in 0 ..< 5 {
          list.contentOffset.y += 30
          window.layoutIfNeeded()
          try await Task.sleep(for: .milliseconds(16))
        }
        let below = rowsBelowTheLine(list)
        if redraws {
          rows.redraws += 1
        }
        list.contentOffset.y += 10
        if settles {
          try await Task.sleep(for: .milliseconds(16))
        }
        if coasts {
          list.delegate?.scrollViewDidEndDecelerating?(list)
        } else {
          list.delegate?.scrollViewDidEndDragging?(list, willDecelerate: false)
        }
        rows.passed = []
        change.apply(to: rows, visible: below.map(\.id))
        try await settle()
        #expect(Set(rows.passed).isSubset(of: below.filter { $0.bottom <= 10 }.map(\.id)), "redraws \(redraws), settles \(settles)")
      }
    }
  }

  @Test func rowsThatWereNeverOnScreenAreNotPassed() async throws {
    let list = try await list()
    let seen = try await drag(list, by: 1000, frames: 5)
    #expect(!Set(rowsAbove(list)).isSubset(of: seen))
    #expect(Set(rows.passed).isSubset(of: seen))
  }

  @Test func aRowThatShrinksUnderAStillFingerIsNotPassed() async throws {
    let list = try await list()
    try await drag(list, by: 40, frames: 13, lift: false)
    let straddling = try #require(rowsAbove(list).last) + 1
    let passed = rows.passed
    rows.heights[straddling] = 10
    try await settle()
    #expect(rows.passed == passed)
  }

  @Test(arguments: [2700, 6000] as [CGFloat], [-35, -90, -300] as [CGFloat])
  func scrollingUpPastRowsOfUnknownHeightPassesNothing(jump: CGFloat, step: CGFloat) async throws {
    rows.heights = Dictionary(uniqueKeysWithValues: rows.ids.map { ($0, [230, 530, 250, 190, 1380][$0 * 7 % 5]) })
    let list = try await list()
    for _ in 0 ..< 3 {
      list.contentOffset.y = min(list.contentOffset.y + jump, list.contentSize.height - 100)
      window.layoutIfNeeded()
      try await drag(list, by: step, frames: 30)
    }
    #expect(rows.passed.isEmpty)
  }

  @Test(arguments: ChangeWhileScrolling.allCases)
  func onlyScrollingPassesRowsWhenTheFeedChanges(_ scenario: ChangeWhileScrolling) async throws {
    rows.heights = [7: 500]
    let list = try await list()
    list.contentOffset.y += 560
    try await settle()
    list.delegate?.scrollViewWillBeginDragging?(list)
    if scenario.coasts {
      list.delegate?.scrollViewDidEndDragging?(list, willDecelerate: true)
      list.delegate?.scrollViewWillBeginDecelerating?(list)
    }
    var scrolledPast: Set<Int> = []
    for frame in 0 ..< 8 {
      let below = rowsBelowTheLine(list)
      scrolledPast.formUnion(below.filter { $0.bottom <= scenario.step }.map(\.id))
      let change = {
        guard frame == 4 else { return }
        withAnimation(scenario.isAnimated ? .default : nil) { scenario.change.apply(to: rows, visible: below.map(\.id)) }
      }
      if scenario.moment == .beforeScroll {
        change()
      }
      list.contentOffset.y += scenario.step
      if scenario.moment == .afterScroll {
        change()
      }
      window.layoutIfNeeded()
      if scenario.moment == .afterLayout {
        change()
      }
      try await Task.sleep(for: .milliseconds(16))
    }
    if scenario.coasts {
      list.delegate?.scrollViewDidEndDecelerating?(list)
    } else {
      list.delegate?.scrollViewDidEndDragging?(list, willDecelerate: false)
    }
    try await settle()
    #expect(Set(rows.passed).isSubset(of: scrolledPast))
  }

  private func rowsBelowTheLine(_ list: UICollectionView) -> [(id: Int, bottom: CGFloat)] {
    let line = list.contentOffset.y + list.adjustedContentInset.top
    return list.visibleCells.compactMap { cell in
      list.indexPath(for: cell).flatMap { rows.ids.indices.contains($0.item) ? (rows.ids[$0.item], cell.frame.maxY - 1 - line) : nil }
    }.filter { $0.1 > 0 }.sorted { $0.1 < $1.1 }
  }

  @Test func scrollingBackUpPassesNothing() async throws {
    let list = try await list()
    list.contentOffset.y += 3000
    try await settle()
    #expect(rows.passed.isEmpty)
    try await drag(list, by: -20, frames: 60)
    #expect(rows.passed.isEmpty)
  }

  @Test(arguments: [150, 300, 700, 1500] as [CGFloat])
  func rowsSeenBeforeAJumpAreNotPassedWhenScrollingBackUp(jump: CGFloat) async throws {
    let list = try await list()
    list.contentOffset.y += jump
    try await settle()
    try await drag(list, by: -20, frames: Int(jump / 20))
    #expect(rows.passed.isEmpty)
  }

  @Test func rowsMovedWithoutScrollingAreNotPassed() async throws {
    let list = try await list()
    list.contentOffset.y += 2000
    try await settle()
    rows.height = 60
    try await settle()
    rows.height = 100
    try await settle()
    withAnimation { rows.ids.removeAll { $0 % 3 == 0 } }
    try await Task.sleep(for: .milliseconds(700))
    rows.ids = Array(100 ..< 180)
    try await settle()
    #expect(rows.passed.isEmpty)
  }
}

@MainActor
struct ListScrollStateTests {
  private let scroll = ListScrollState()

  init() {
    scroll.isUserScrolling = true
  }

  private func passes(removed: CGFloat, reportedAt position: ListScrollState.Position? = nil, whenListMovesTo offset: CGFloat, andNextRowFrom old: CGFloat, to new: CGFloat) -> Bool {
    var passed = false
    let previous = scroll.position
    scroll.moved(to: offset)
    scroll.remove(.init(distanceBelowTop: removed, position: position ?? previous) { passed = true })
    scroll.move(.init(distanceBelowTop: old, position: previous) {}, to: new)
    return passed
  }

  private func passes(rowFrom old: CGFloat, reportedAt position: ListScrollState.Position, to new: CGFloat) -> Bool {
    var passed = false
    scroll.move(.init(distanceBelowTop: old, position: position) { passed = true }, to: new)
    return passed
  }

  @Test func aRowRemovedByAFlickIsPassed() {
    #expect(passes(removed: 300, whenListMovesTo: 350, andNextRowFrom: 600, to: 250))
  }

  @Test func aRowRemovedBelowTheTopIsNotPassed() {
    #expect(!passes(removed: 300, whenListMovesTo: 200, andNextRowFrom: 600, to: 400))
  }

  @Test func rowsMeasuredAgainWhileScrollingUpAreNotPassed() {
    #expect(!passes(removed: 300, whenListMovesTo: 600, andNextRowFrom: 600, to: 635))
  }

  @Test func rowsLeftBehindByAnEarlierJumpAreNotPassed() {
    let beforeJump = scroll.position
    scroll.isUserScrolling = false
    scroll.moved(to: 300)
    scroll.isUserScrolling = true
    #expect(!passes(removed: 300, reportedAt: beforeJump, whenListMovesTo: 650, andNextRowFrom: 600, to: 250))
  }

  @Test func rowsRemovedWithoutScrollingAreNotPassed() {
    scroll.isUserScrolling = false
    #expect(!passes(removed: 300, whenListMovesTo: 350, andNextRowFrom: 600, to: 250))
  }

  @Test func aHiddenRowIsNotPassedWhenTheNextOneFillsItsGap() {
    #expect(!passes(removed: 300, whenListMovesTo: 10, andNextRowFrom: 600, to: 290))
  }

  @Test func onlyTheLastScrollStepCountsAfterScrollingStops() {
    let beforeLastStep = scroll.position
    scroll.moved(to: 10)
    scroll.isUserScrolling = false
    #expect(passes(rowFrom: 8, reportedAt: beforeLastStep, to: -2))
    #expect(!passes(rowFrom: 40, reportedAt: beforeLastStep, to: -200))
  }

  @Test func aRowAheadOfTheListWaitsForItsNextStep() {
    var passed = false
    let start = scroll.position
    scroll.moved(to: 34)
    scroll.move(.init(distanceBelowTop: 44, position: start) { passed = true }, to: -12)
    #expect(!passed)
    scroll.moved(to: 75)
    #expect(passed)
  }

  @Test(arguments: zip([170.7, 14], [-11.3, -61.7]))
  func aRowThatMovesBeforeTheListIsPassedWhenTheListCatchesUp(old: CGFloat, new: CGFloat) {
    var passed = false
    scroll.moved(to: 2805)
    scroll.move(.init(distanceBelowTop: old, position: scroll.position) { passed = true }, to: new)
    #expect(!passed)
    scroll.moved(to: 2805 + old - new)
    #expect(passed)
  }

  @Test func aRowMovedByTheFeedBeforeADragIsNotPassedByIt() {
    var passed = false
    scroll.isUserScrolling = false
    scroll.move(.init(distanceBelowTop: 8, position: scroll.position) { passed = true }, to: -12)
    scroll.isUserScrolling = true
    scroll.moved(to: 20)
    #expect(!passed)
  }

  @Test func aRowHiddenBetweenScrollStepsIsNotPassed() {
    var passed = false
    scroll.remove(.init(distanceBelowTop: 20, position: scroll.position) { passed = true })
    scroll.move(.init(distanceBelowTop: 200, position: scroll.position) {}, to: 160)
    scroll.moved(to: 40)
    #expect(!passed)
  }

  @Test(arguments: [10, 60, 400])
  func aRowMovedByTheFeedBetweenScrollStepsIsNotPassed(nextStep: CGFloat) {
    var passed = false
    scroll.moved(to: 100)
    scroll.move(.init(distanceBelowTop: 8, position: scroll.position) { passed = true }, to: -192)
    scroll.moved(to: 100 + nextStep)
    scroll.moved(to: 1000)
    #expect(!passed)
  }

  @Test(arguments: [true, false])
  func aRowMovedByTheFeedDoesNotWait(keepsScrolling: Bool) {
    var passed = false
    let start = scroll.position
    scroll.moved(to: 10)
    scroll.move(.init(distanceBelowTop: 200, position: start) { passed = true }, to: -300)
    scroll.isUserScrolling = keepsScrolling
    scroll.moved(to: keepsScrolling ? 20 : 400)
    scroll.isUserScrolling = true
    scroll.moved(to: 800)
    #expect(!passed)
  }
}
