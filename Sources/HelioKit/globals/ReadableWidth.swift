import SwiftUI

enum ReadableWidth {
  static let max: CGFloat = 700

  static func contentWidth(column: CGRect, visibleWidth: CGFloat, division: CGRect?) -> CGFloat {
    let spansHinge = division.map { column.minX < $0.midX && $0.midX < column.maxX } ?? false
    return spansHinge ? visibleWidth : min(visibleWidth, max)
  }
}

private struct PaneHingeEdgesKey: EnvironmentKey {
  static let defaultValue: Edge.Set = []
}

extension EnvironmentValues {
  var paneHingeEdges: Edge.Set {
    get { self[PaneHingeEdgesKey.self] }
    set { self[PaneHingeEdgesKey.self] = newValue }
  }
}

private struct ReadableInsetKey: EnvironmentKey {
  static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
  var readableInset: CGFloat {
    get { self[ReadableInsetKey.self] }
    set { self[ReadableInsetKey.self] = newValue }
  }
}

private struct ColumnContentWidth: ViewModifier {
  @Environment(\.windowMetrics) private var metrics
  @State private var contentWidth: CGFloat = 0
  @State private var readableInset: CGFloat = 0
  @State private var pendingContentWidth: CGFloat?

  func body(content: Content) -> some View {
    let resolvedContentWidth = contentWidth > 0 ? contentWidth : min(metrics.contentWidth, ReadableWidth.max)
    content
      .environment(\.contentWidth, resolvedContentWidth)
      .environment(\.readableInset, readableInset)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { newFrame in
        let visible = newFrame.intersection(metrics.contentFrame).width
        let width = newFrame.width > 0 ? (visible > 0 ? visible : newFrame.width) : metrics.contentWidth
        let nextContent = ReadableWidth.contentWidth(column: newFrame.width > 0 ? newFrame : metrics.contentFrame, visibleWidth: width, division: metrics.divisionFrame)
        let nextInset = ((width - nextContent) / 2).rounded(.down)
        if contentWidth == 0 {
          contentWidth = nextContent
          readableInset = nextInset
        } else {
          #if targetEnvironment(macCatalyst)
            if nextInset != readableInset {
              readableInset = nextInset
            }
            let nextPending: CGFloat? = nextContent == contentWidth ? nil : nextContent
            if pendingContentWidth != nextPending {
              pendingContentWidth = nextPending
            }
          #else
            if contentWidth != nextContent {
              contentWidth = nextContent
            }
            if readableInset != nextInset {
              readableInset = nextInset
            }
          #endif
        }
      }
    #if targetEnvironment(macCatalyst)
      .task(id: pendingContentWidth) {
        guard let pending = pendingContentWidth else { return }
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        if contentWidth != pending {
          contentWidth = pending
        }
        pendingContentWidth = nil
      }
    #endif
  }
}

extension View {
  func columnContentWidth() -> some View {
    modifier(ColumnContentWidth())
  }

  func readableWidth() -> some View {
    modifier(ReadableInsetModifier())
  }

  func ignoresPaneHingeInsets() -> some View {
    modifier(PaneHingeInsetsModifier())
  }
}

private struct PaneHingeInsetsModifier: ViewModifier {
  @Environment(\.paneHingeEdges) private var edges

  func body(content: Content) -> some View {
    content.ignoresSafeArea(.container, edges: edges)
  }
}

private struct ReadableInsetModifier: ViewModifier {
  @Environment(\.readableInset) private var inset

  func body(content: Content) -> some View {
    content.safeAreaPadding(.horizontal, inset)
  }
}
