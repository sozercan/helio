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
  private final class FrameBox {
    var frame: CGRect = .zero
  }

  @Environment(\.windowMetrics) private var metrics
  @State private var contentWidth: CGFloat = 0
  @State private var readableInset: CGFloat = 0
  @State private var pendingContentWidth: CGFloat?
  @State private var lastFrame = FrameBox()

  func body(content: Content) -> some View {
    let resolvedContentWidth = contentWidth > 0 ? contentWidth : min(metrics.contentWidth, ReadableWidth.max)
    content
      .environment(\.contentWidth, resolvedContentWidth)
      .environment(\.readableInset, readableInset)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { newFrame in
        lastFrame.frame = newFrame
        updateMetrics(for: newFrame, contentFrame: metrics.contentFrame, divisionFrame: metrics.divisionFrame)
      }
      .onChange(of: metrics.contentFrame) { _, newContentFrame in
        if lastFrame.frame.width > 0 {
          updateMetrics(for: lastFrame.frame, contentFrame: newContentFrame, divisionFrame: metrics.divisionFrame)
        }
      }
      .onChange(of: metrics.divisionFrame) { _, newDivisionFrame in
        if lastFrame.frame.width > 0 {
          updateMetrics(for: lastFrame.frame, contentFrame: metrics.contentFrame, divisionFrame: newDivisionFrame)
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

  private func updateMetrics(for frame: CGRect, contentFrame: CGRect, divisionFrame: CGRect?) {
    let visible = frame.intersection(contentFrame).width
    let width = frame.width > 0 ? (visible > 0 ? visible : frame.width) : metrics.contentWidth
    let nextContent = ReadableWidth.contentWidth(column: frame.width > 0 ? frame : contentFrame, visibleWidth: width, division: divisionFrame)
    let nextInset = ((width - nextContent) / 2).rounded(.down)
    #if targetEnvironment(macCatalyst)
      let slidingIn = visible > 0 && visible < frame.width
    #else
      let slidingIn = false
    #endif
    if contentWidth == 0, !slidingIn {
      contentWidth = nextContent
      readableInset = nextInset
      pendingContentWidth = nil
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
