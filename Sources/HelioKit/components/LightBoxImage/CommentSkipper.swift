import Defaults
import SwiftUI

struct CommentSkipper: View {
  @Binding var topVisibleCommentId: String?
  @Binding var previousScrollTarget: String?

  var thread: CommentThread
  var seenCommentIDs: Set<String>?
  var activeUsername: String?
  var userScrollGeneration: Int = 0
  var currentVisibleCommentID: () -> String? = { nil }
  var reader: ScrollViewProxy

  @Default(.CommentsSectionDefSettings) private var commentsSectionDefSettings
  @State private var lastTarget: String?

  var body: some View {
    let mode = commentsSectionDefSettings.commentSkipperMode
    let targets = mode != .threads
      ? CommentJumpNavigator.targetIDs(
        in: thread,
        mode: mode,
        seenCommentIDs: seenCommentIDs,
        activeUsername: activeUsername,
      )
      : []
    let hasMatches = !targets.isEmpty
    let isOP = mode == .originalPoster
    let position = lastTarget.flatMap { targets.firstIndex(of: $0) }.map { $0 + 1 }

    VStack(spacing: 1) {
      if hasMatches {
        Text(isOP ? String(localized: "OP") : String(localized: "NEW"))
          .font(.system(size: 8, weight: .bold))
          .tracking(0.4)
        Group {
          if let position {
            Text("\(position)/\(targets.count)")
          } else {
            Text(targets.count, format: .number)
          }
        }
        .font(.caption2.monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.65)
      }
      Image(systemName: "chevron.down")
        .fontSize(hasMatches ? 16 : 20, .semibold)
    }
    .frame(width: 50)
    .frame(width: 56, height: 56)
    .contentShape(Circle())
    .foregroundStyle(hasMatches ? Color.accentColor : .primary)
    .floating()
    .gesture(
      LongPressGesture(minimumDuration: 0.35)
        .onEnded { _ in
          Hap.shared.play(intensity: 0.75, sharpness: 0.9)
          withAnimation {
            jump(direction: -1, targets: targets)
          }
        }
        .exclusively(
          before: TapGesture().onEnded {
            Hap.shared.play(intensity: 0.75, sharpness: 0.9)
            withAnimation {
              jump(direction: 1, targets: targets)
            }
          },
        ),
    )
    .focusable()
    .onKeyPress(keys: [.space, .return]) { _ in
      Hap.shared.play(intensity: 0.75, sharpness: 0.9)
      withAnimation {
        jump(direction: 1, targets: targets)
      }
      return .handled
    }
    .onChange(of: userScrollGeneration) { _, _ in
      lastTarget = nil
    }
    .onChange(of: mode) { _, _ in
      lastTarget = nil
    }
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isButton)
    .accessibilityLabel(Text(hasMatches ? (isOP ? "Next comment by the original poster" : "Jump to Next New Comment") : "Jump to Next Comment"))
    .accessibilityValue(position.map { Text("\($0) of \(targets.count)") } ?? (hasMatches ? Text(targets.count, format: .number) : Text("")))
    .accessibilityHint("Long press to jump to previous")
    .accessibilityAction {
      Hap.shared.play(intensity: 0.75, sharpness: 0.9)
      withAnimation {
        jump(direction: 1, targets: targets)
      }
    }
    .accessibilityAction(named: hasMatches ? (isOP ? "Previous comment by the original poster" : "Jump to Previous New Comment") : "Jump to Previous Comment") {
      Hap.shared.play(intensity: 0.75, sharpness: 0.9)
      withAnimation {
        jump(direction: -1, targets: targets)
      }
    }
  }

  private func jump(direction: Int, targets: [String]) {
    if !targets.isEmpty {
      let reusableCursor = lastTarget.flatMap { targets.contains($0) ? $0 : nil }
      let current = reusableCursor ?? currentVisibleCommentID() ?? topVisibleCommentId
      let ordered = reusableCursor == nil ? CommentJumpNavigator.orderedCommentIDs(in: thread) : []
      guard let next = CommentJumpNavigator.step(targets: targets, orderedIDs: ordered, currentID: current, direction: direction) else { return }
      reader.scrollTo(next, anchor: .top)
      lastTarget = next
      return
    }

    let threadTargets = thread.roots.map(\.id)
    guard let first = threadTargets.first else { return }
    if direction < 0 {
      let current = topVisibleCommentId ?? previousScrollTarget
      guard let prev = CommentJumpNavigator.step(targets: threadTargets, currentID: current, direction: -1) else { return }
      reader.scrollTo(prev, anchor: .top)
      topVisibleCommentId = prev
      previousScrollTarget = prev
      return
    }

    if topVisibleCommentId == nil {
      reader.scrollTo(first, anchor: .top)
      topVisibleCommentId = first
      return
    }

    if let topVisibleCommentId {
      let topVisibleCommentIndex = threadTargets.firstIndex(of: topVisibleCommentId) ?? 0
      if topVisibleCommentId == previousScrollTarget {
        let nextIndex = min(topVisibleCommentIndex + 1, threadTargets.count - 1)
        reader.scrollTo(threadTargets[nextIndex], anchor: .top)
        previousScrollTarget = nextIndex < threadTargets.count - 1 ? threadTargets[nextIndex + 1] : nil
      } else {
        let nextIndex = min(topVisibleCommentIndex + 1, threadTargets.count - 1)
        reader.scrollTo(threadTargets[nextIndex], anchor: .top)
        previousScrollTarget = topVisibleCommentId
      }
    }
  }
}
