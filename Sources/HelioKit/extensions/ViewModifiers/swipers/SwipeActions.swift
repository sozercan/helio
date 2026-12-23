import SwiftUI

enum SwipeTrigger<Action: SwipeAction>: Equatable {
  case idle
  case first(Action)
  case second(Action)

  var action: Action {
    switch self {
    case .idle: .none
    case let .first(action), let .second(action): action
    }
  }

  var level: Int {
    switch self {
    case .idle: 0
    case .first: 1
    case .second: 2
    }
  }
}

struct SwipeUI<Action: SwipeAction>: ViewModifier {
  @Environment(\.enableSwipeAnywhere) private var enableSwipeAnywhere
  @Environment(\.replyModal) private var replies
  @Environment(\.screenAccount) private var account
  @State private var dragAmount: CGFloat = 0
  @State private var offset: CGFloat?
  @State private var trigger: SwipeTrigger<Action> = .idle
  @State private var pressed = false
  @State private var enableBG = false

  let offsetYAction: CGFloat
  let controlledDragAmount: Binding<CGFloat>?
  let controlledIsSource: Bool
  let onTapAction: () -> Void
  let actionsSet: SwipeActionsSet<Action>
  weak var entity: Action.Entity?
  let skipAnimation: Bool

  private var drag: Binding<CGFloat> {
    controlledDragAmount ?? $dragAmount
  }

  private var gestureActive: Bool {
    !enableSwipeAnywhere && actionsSet.hasAnyActions
  }

  private static var threshold: CGFloat {
    75
  }

  static func clampedDragOffset(translationWidth x: CGFloat, initialOffset offset: CGFloat, actionsSet: SwipeActionsSet<Action>) -> CGFloat {
    let delta = x - offset
    let allowed = delta > 0 ? actionsSet.hasRightActions : actionsSet.hasLeftActions
    return allowed ? delta : 0
  }

  static func triggeredAction(for offset: CGFloat, actionsSet: SwipeActionsSet<Action>, entity: Action.Entity?, account: ScreenAccount? = nil) -> SwipeTrigger<Action> {
    guard let entity, abs(offset) >= threshold else { return .idle }
    let second = offset > 0 ? actionsSet.rightSecond : actionsSet.leftSecond
    if abs(offset) >= 2 * threshold, second.command.enabled(entity, account) {
      return .second(second)
    }
    let first = offset > 0 ? actionsSet.rightFirst : actionsSet.leftFirst
    return first.command.enabled(entity, account) ? .first(first) : .idle
  }

  private func handleDragChanged(_ value: DragGesture.Value) {
    let x = value.translation.width
    if offset == nil, x != 0 {
      guard !BackSwipe.inProgress else { return }
      offset = x
    }
    guard let offset else { return }
    drag.wrappedValue = Self.clampedDragOffset(translationWidth: x, initialOffset: offset, actionsSet: actionsSet)
  }

  private func handleDragEnded(_ value: DragGesture.Value) {
    let action = Self.triggeredAction(for: drag.wrappedValue, actionsSet: actionsSet, entity: entity, account: account).action
    offset = nil
    let distance = abs(value.translation.width)
    let velocity = distance > 0 ? abs(value.predictedEndTranslation.width / distance) : 0
    withAnimation(motionAware(.interpolatingSpring(stiffness: 150, damping: 16, initialVelocity: velocity < 3.75 ? 0 : velocity * 2))) {
      drag.wrappedValue = 0
    } completion: {
      enableBG = false
    }
    guard action != .none, let entity else { return }
    Task { await action.command.run(entity, SwipeContext(account: account, replies: replies)) }
  }

  private func handleDragOffsetChange(_ x: CGFloat) {
    guard controlledIsSource else { return }
    if x != 0 {
      enableBG = true
    }
    let next = Self.triggeredAction(for: x, actionsSet: actionsSet, entity: entity, account: account)
    guard next != trigger else { return }
    let animation: Animation = switch next {
    case .idle where x == 0: .interpolatingSpring(stiffness: 150, damping: 17)
    case .second: .default.speed(2)
    default: .interpolatingSpring(stiffness: 200, damping: 15, initialVelocity: next.level > trigger.level ? 35 : 0)
    }
    withAnimation(motionAware(animation)) { trigger = next }
  }

  private func indicator(at x: CGFloat, entity: Action.Entity) -> some View {
    let first = x > 0 ? actionsSet.rightFirst : actionsSet.leftFirst
    let second = x > 0 ? actionsSet.rightSecond : actionsSet.leftSecond
    let preview = first == .none ? second : first
    let command = (trigger == .idle ? preview : trigger.action).command
    let active = command.active(entity, account)
    let style = command.style
    let progress = min(1, abs(x) / Self.threshold)
    let scale: CGFloat = switch trigger {
    case .idle: max(0.001, progress * 1.75 - 0.9)
    case .first: 1
    case .second: 1.1
    }

    return Image(systemName: active ? style.icon.active : style.icon.normal)
      .contentTransition(.symbolEffect)
      .frame(36)
      .background(Circle().fill(Color.hex(active ? style.bgColor.active : style.bgColor.normal)))
      .foregroundStyle(Color.hex(style.color.normal))
      .compositingGroup()
      .fontSize(16, .semibold)
      .scaleEffect(scale)
      .opacity(max(0, progress * 1.9 - 0.9))
      .frame(width: abs(x))
      .offset(x: x > 0 ? -8 : 8, y: offsetYAction)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: x > 0 ? .leading : .trailing)
      .allowsHitTesting(false)
      .transition(.identity)
  }

  func body(content: Content) -> some View {
    content
      .overlay { Color.primary.opacity(pressed ? 0.1 : 0) }
      .offset(x: controlledDragAmount == nil ? dragAmount : 0)
      .background {
        if gestureActive, controlledIsSource, enableBG, let entity {
          indicator(at: drag.wrappedValue, entity: entity)
        }
      }
      .onTapGesture {
        onTapAction()
        if !skipAnimation {
          withAnimation(.easeIn(duration: 0.15)) { pressed = true }
          doThisAfter(0.5) {
            withAnimation(.easeIn(duration: 0.15)) { pressed = false }
          }
        }
      }
      .gesture(
        gestureActive
          ? DragGesture(minimumDistance: 30, coordinateSpace: .local)
          .onChanged(handleDragChanged)
          .onEnded(handleDragEnded)
          : nil,
        including: gestureActive ? .all : .subviews,
      )
      .onChange(of: drag.wrappedValue) { _, value in handleDragOffsetChange(value) }
      .sensoryFeedback(trigger: trigger) { old, new in
        guard Hap.enabled, new != .idle || drag.wrappedValue != 0 else { return nil }
        return .impact(flexibility: new.level > old.level ? .rigid : .soft)
      }
  }
}

struct SwipeMenu<Action: SwipeAction>: View {
  @Environment(\.replyModal) private var replies
  @Environment(\.screenAccount) private var account
  let actions: [Action]
  let entity: Action.Entity

  var body: some View {
    ForEach(actions) { action in
      let command = action.command
      if command.enabled(entity, account) {
        let active = command.active(entity, account)
        let style = command.style
        Button {
          Task { await command.run(entity, SwipeContext(account: account, replies: replies)) }
        } label: {
          Label(active ? "Undo \(style.label.lowercased())" : style.label, systemImage: active ? style.icon.active : style.icon.normal)
            .foregroundStyle(Color.hex(style.bgColor.normal == "353439" ? style.color.normal : style.bgColor.normal))
        }
      }
    }
  }
}

extension View {
  func swipyUI<Action: SwipeAction>(
    offsetYAction: CGFloat = 0,
    controlledDragAmount: Binding<CGFloat>? = nil,
    controlledIsSource: Bool = true,
    onTap: @escaping () -> Void,
    actionsSet: SwipeActionsSet<Action>,
    entity: Action.Entity,
    skipAnimation: Bool = false,
  ) -> some View {
    modifier(SwipeUI(
      offsetYAction: offsetYAction,
      controlledDragAmount: controlledDragAmount,
      controlledIsSource: controlledIsSource,
      onTapAction: onTap,
      actionsSet: actionsSet,
      entity: entity,
      skipAnimation: skipAnimation,
    ))
  }
}
