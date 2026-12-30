import SwiftUI

@MainActor
final class ListScrollState {
  struct Row {
    let bottom: CGFloat
    let position: Position
    let action: () -> Void
  }

  struct Position: Equatable {
    var offset: CGFloat = 0
    var jumps = 0
  }

  var visibleFrame = CGRect.zero
  var isUserScrolling = false
  private(set) var position = Position()
  private var isMovingDown = false
  private var removed: [Row] = []

  func moved(to offset: CGFloat) {
    isMovingDown = isUserScrolling && offset > position.offset
    position.offset = offset
    if !isUserScrolling {
      position.jumps += 1
    }
    removed = []
  }

  func remove(_ row: Row) {
    removed.append(row)
  }

  func move(_ row: Row, to bottom: CGFloat) {
    guard isMovingDown, row.position.jumps == position.jumps, row.position.offset < position.offset else { return }
    let distance = row.bottom - bottom
    for other in removed + [row] where other.position == row.position {
      if other.bottom > visibleFrame.minY, other.bottom - distance <= visibleFrame.minY {
        other.action()
      }
    }
    removed.removeAll { $0.position == row.position }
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
      .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { scroll.moved(to: $1) }
      .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { scroll.visibleFrame = $0 }
  }
}

private struct ScrolledPastModifier: ViewModifier {
  let action: () -> Void
  @Environment(\.listScrollState) private var scroll
  @SilentState private var row: ListScrollState.Row?

  func body(content: Content) -> some View {
    content
      .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { bottom in
        guard let scroll else { return }
        if let row {
          scroll.move(row, to: bottom)
        }
        row = .init(bottom: bottom, position: scroll.position, action: action)
      }
      .onDisappear {
        if let row {
          scroll?.remove(row)
        }
        row = nil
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
