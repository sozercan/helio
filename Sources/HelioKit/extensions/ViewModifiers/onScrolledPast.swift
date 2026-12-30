import SwiftUI

@MainActor
final class ListScrollState {
  struct Row {
    let distanceBelowTop: CGFloat
    let position: Position
    let action: () -> Void
  }

  struct Position: Equatable {
    var offset: CGFloat = 0
    var jumps = 0
  }

  var visibleTop: CGFloat = 0
  var isUserScrolling = false
  private(set) var position = Position()
  private var removed: [Row] = []
  private var aheadOfOffset: [(row: Row, exactScroll: CGFloat?)] = []

  func moved(to offset: CGFloat) {
    position.offset = offset
    if !isUserScrolling {
      position.jumps += 1
    }
    for (row, exactScroll) in aheadOfOffset {
      guard let scrolled = scrolled(since: row.position), row.distanceBelowTop <= scrolled else { continue }
      if let exactScroll, abs(scrolled - exactScroll) >= 1 {
        continue
      }
      row.action()
    }
    aheadOfOffset = []
    removed = []
  }

  func remove(_ row: Row) {
    removed.append(row)
  }

  func move(_ row: Row, to distanceBelowTop: CGFloat) {
    guard let scrolled = scrolled(since: row.position) else { return }
    let moved = row.distanceBelowTop - distanceBelowTop
    if scrolled == 0, isUserScrolling, row.distanceBelowTop > 0, distanceBelowTop <= 0 {
      aheadOfOffset.append((row, moved))
    }
    guard scrolled > 0 else { return }
    for other in removed + [row] where other.position == row.position {
      guard other.distanceBelowTop > 0, other.distanceBelowTop <= moved else { continue }
      if other.distanceBelowTop <= scrolled {
        other.action()
      } else {
        aheadOfOffset.append((other, nil))
      }
    }
    removed.removeAll { $0.position == row.position }
  }

  private func scrolled(since position: Position) -> CGFloat? {
    position.jumps == self.position.jumps ? self.position.offset - position.offset : nil
  }
}

extension EnvironmentValues {
  @Entry var listScrollState: ListScrollState?
}

private struct TracksRowsScrolledPast: ViewModifier {
  @State private var scroll = ListScrollState()

  func body(content: Content) -> some View {
    content
      .environment(\.listScrollState, scroll)
      .onScrollPhaseChange { scroll.isUserScrolling = $1 == .interacting || $1 == .decelerating }
      .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { scroll.moved(to: $1) }
      .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { scroll.visibleTop = $0 }
  }
}

private struct ScrolledPastModifier: ViewModifier {
  private final class Sample {
    var row: ListScrollState.Row?
  }

  let action: () -> Void
  @Environment(\.listScrollState) private var scroll
  @State private var sample = Sample()

  func body(content: Content) -> some View {
    content
      .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { bottom in
        guard let scroll else { return }
        let distanceBelowTop = bottom - scroll.visibleTop
        if let row = sample.row {
          scroll.move(row, to: distanceBelowTop)
        }
        sample.row = .init(distanceBelowTop: distanceBelowTop, position: scroll.position, action: action)
      }
      .onDisappear {
        if let row = sample.row {
          scroll?.remove(row)
        }
        sample.row = nil
      }
  }
}

extension View {
  func tracksRowsScrolledPast() -> some View {
    modifier(TracksRowsScrolledPast())
  }

  func onScrolledPast(perform action: @escaping () -> Void) -> some View {
    modifier(ScrolledPastModifier(action: action))
  }
}
