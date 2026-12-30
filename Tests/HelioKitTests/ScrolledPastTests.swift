import SwiftUI
import Testing
@testable import HelioKit

@MainActor
@Observable
private final class Rows {
  var ids = Array(0 ..< 80)
  var height: CGFloat = 100
  var heights: [Int: CGFloat] = [:]
  @ObservationIgnored var passed: [Int] = []
}

private struct RowList: View {
  let rows: Rows

  var body: some View {
    NavigationStack {
      List {
        ForEach(rows.ids, id: \.self) { id in
          VStack(spacing: 0) {
            Color.blue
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
  private func drag(_ list: UICollectionView, by step: CGFloat, frames: Int, thenCoast: Bool = false, lift: Bool = true) async throws -> Set<Int> {
    var seen = visible(list)
    list.delegate?.scrollViewWillBeginDragging?(list)
    for frame in 0 ..< frames {
      if thenCoast, frame == frames / 2 {
        list.delegate?.scrollViewDidEndDragging?(list, willDecelerate: true)
        list.delegate?.scrollViewWillBeginDecelerating?(list)
      }
      list.contentOffset.y += step
      window.layoutIfNeeded()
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
    scroll.visibleFrame = CGRect(x: 0, y: 100, width: 390, height: 700)
    scroll.isUserScrolling = true
  }

  private func passes(removed: CGFloat, reportedAt position: ListScrollState.Position? = nil, whenListMovesTo offset: CGFloat, andNextRowFrom old: CGFloat, to new: CGFloat) -> Bool {
    var passed = false
    let previous = scroll.position
    scroll.moved(to: offset)
    scroll.remove(.init(bottom: removed, position: position ?? previous) { passed = true })
    scroll.move(.init(bottom: old, position: previous) {}, to: new)
    return passed
  }

  @Test func aRowRemovedByAFlickIsPassed() {
    #expect(passes(removed: 400, whenListMovesTo: 350, andNextRowFrom: 700, to: 350))
  }

  @Test func aRowRemovedBelowTheLineIsNotPassed() {
    #expect(!passes(removed: 400, whenListMovesTo: 200, andNextRowFrom: 700, to: 500))
  }

  @Test func rowsMeasuredAgainWhileScrollingUpAreNotPassed() {
    #expect(!passes(removed: 400, whenListMovesTo: 600, andNextRowFrom: 700, to: 735))
  }

  @Test func aRowLeftBehindByAnEarlierJumpIsNotPassed() {
    let beforeJump = scroll.position
    scroll.isUserScrolling = false
    scroll.moved(to: 300)
    scroll.isUserScrolling = true
    #expect(!passes(removed: 400, reportedAt: beforeJump, whenListMovesTo: 650, andNextRowFrom: 700, to: 350))
  }

  @Test func rowsRemovedWithoutScrollingAreNotPassed() {
    scroll.isUserScrolling = false
    #expect(!passes(removed: 400, whenListMovesTo: 350, andNextRowFrom: 700, to: 350))
  }
}
