import Defaults
import Foundation
import SwiftUI

enum TriggeredAction: Int {
  case leftFirst = 1
  case leftSecond = 2
  case rightFirst = 3
  case rightSecond = 4
  case none = 0
}

struct SwipeUI<T: GenericRedditEntityDataType, B: Hashable>: ViewModifier {
  @Environment(\.enableSwipeAnywhere) private var enableSwipeAnywhere
  @Environment(\.replyModal) private var replies
  @State private var dragAmount: CGFloat = 0
  @State private var offset: CGFloat?
  @State private var triggeredAction: TriggeredAction = .none
  @State private var pressed = false
  @State private var enableBG = false

  var offsetYAction: CGFloat = 0
  var controlledDragAmount: Binding<CGFloat>?
  var controlledIsSource = true
  var onTapAction: (() -> Void)?
  var actionsSet: SwipeActionsSet
  weak var entity: GenericRedditEntity<T, B>?
  var disabled: Bool = false
  var skipAnimation: Bool

  func infoRight() -> (SwipeActionItem, SwipeActionItem, SwipeActionItem, Bool)? {
    let rightFirstNil = actionsSet.rightFirst.id == "none"
    let rightSecondNil = actionsSet.rightSecond.id == "none"
    var isSecond = false
    if !rightFirstNil || !rightSecondNil {
      var icon = !rightFirstNil ? actionsSet.rightFirst.icon : actionsSet.rightSecond.icon
      var textColor = !rightFirstNil ? actionsSet.rightFirst.color : actionsSet.rightSecond.color
      var bgColor = !rightFirstNil ? actionsSet.rightFirst.bgColor : actionsSet.rightSecond.bgColor
      if actionsSet.rightSecond.id != "none", triggeredAction == .rightSecond {
        icon = actionsSet.rightSecond.icon
        textColor = actionsSet.rightSecond.color
        bgColor = actionsSet.rightSecond.bgColor
        isSecond = true
      }
      return (icon, textColor, bgColor, isSecond)
    }
    return nil
  }

  func infoLeft() -> (SwipeActionItem, SwipeActionItem, SwipeActionItem, Bool)? {
    let leftFirstNil = actionsSet.leftFirst.id == "none"
    let leftSecondNil = actionsSet.leftSecond.id == "none"
    var isSecond = false
    if !leftFirstNil || !leftSecondNil {
      var icon = !leftFirstNil ? actionsSet.leftFirst.icon : actionsSet.leftSecond.icon
      var textColor = !leftFirstNil ? actionsSet.leftFirst.color : actionsSet.leftSecond.color
      var bgColor = !leftFirstNil ? actionsSet.leftFirst.bgColor : actionsSet.leftSecond.bgColor
      if actionsSet.leftSecond.id != "none", triggeredAction == .leftSecond {
        icon = actionsSet.leftSecond.icon
        textColor = actionsSet.leftSecond.color
        bgColor = actionsSet.leftSecond.bgColor
        isSecond = true
      }
      return (icon, textColor, bgColor, isSecond)
    }
    return nil
  }

  private var gestureActive: Bool {
    !disabled && !enableSwipeAnywhere && actionsSet.hasAnyActions
  }

  static func clampedDragOffset(translationWidth x: CGFloat, initialOffset offset: CGFloat, actionsSet: SwipeActionsSet) -> CGFloat {
    let delta = x - offset
    if delta > 0, !actionsSet.hasRightActions {
      return 0
    }
    if delta < 0, !actionsSet.hasLeftActions {
      return 0
    }
    return delta
  }

  @MainActor
  static func triggeredAction(for offset: CGFloat, actionsSet: SwipeActionsSet, entity: GenericRedditEntity<T, B>?) -> TriggeredAction {
    guard let entity, offset != 0 else { return .none }
    var triggering: TriggeredAction = .none
    if actionsSet.rightFirst.id != "none", actionsSet.rightFirst.enabled(entity), offset >= firstActionThreshold {
      triggering = .rightFirst
    }
    if actionsSet.rightSecond.id != "none", actionsSet.rightSecond.enabled(entity), offset >= secondActionThreshold {
      triggering = .rightSecond
    }
    if actionsSet.leftFirst.id != "none", actionsSet.leftFirst.enabled(entity), offset <= -firstActionThreshold {
      triggering = .leftFirst
    }
    if actionsSet.leftSecond.id != "none", actionsSet.leftSecond.enabled(entity), offset <= -secondActionThreshold {
      triggering = .leftSecond
    }
    return triggering
  }

  private static var firstActionThreshold: CGFloat {
    75
  }

  private static var secondActionThreshold: CGFloat {
    150
  }

  private func execute(_ action: TriggeredAction) {
    guard action != .none, let entity else { return }
    ReplyModalInstance.$source.withValue(replies) {
      perform(action, on: entity)
    }
  }

  private func perform(_ action: TriggeredAction, on entity: GenericRedditEntity<T, B>) {
    Task(priority: .background) {
      switch action {
      case .leftFirst:
        await actionsSet.leftFirst.action(entity)
      case .leftSecond:
        await actionsSet.leftSecond.action(entity)
      case .rightFirst:
        await actionsSet.rightFirst.action(entity)
      case .rightSecond:
        await actionsSet.rightSecond.action(entity)
      case .none:
        break
      }
    }
  }

  private func handleDragChanged(_ val: DragGesture.Value) {
    let x = val.translation.width
    if offset == nil, x != 0 {
      guard !BackSwipe.inProgress else { return }
      offset = x
    }
    if let offset {
      let clamped = Self.clampedDragOffset(translationWidth: x, initialOffset: offset, actionsSet: actionsSet)
      if controlledDragAmount != nil {
        controlledDragAmount?.wrappedValue = clamped
      } else {
        dragAmount = clamped
      }
    }
  }

  private func handleDragEnded(_ val: DragGesture.Value) {
    let finalOffset = controlledDragAmount?.wrappedValue ?? dragAmount
    let actionToRun = Self.triggeredAction(for: finalOffset, actionsSet: actionsSet, entity: entity)
    let x = val.translation.width
    let predictedEnd = val.predictedEndTranslation.width
    offset = nil
    let distance = abs(0 - x)
    var initialVel = distance > 0 ? abs(predictedEnd / distance) : 0
    initialVel = initialVel < 3.75 ? 0 : initialVel * 2

    withAnimation(motionAware(.interpolatingSpring(stiffness: 150, damping: 16, initialVelocity: initialVel))) {
      if controlledDragAmount != nil {
        controlledDragAmount?.wrappedValue = 0
      } else {
        dragAmount = 0
      }
    } completion: {
      enableBG = false
    }

    execute(actionToRun)
  }

  private func handleDragOffsetChange(_ newValue: CGFloat) {
    if !controlledIsSource {
      return
    }
    if !enableBG, newValue != 0 {
      enableBG = true
    }
    let triggering = Self.triggeredAction(for: newValue, actionsSet: actionsSet, entity: entity)
    if triggering != triggeredAction {
      let increasing = triggering.rawValue > triggeredAction.rawValue
      let isSecond = triggering == .leftSecond || triggering == .rightSecond
      let animation: Animation = newValue == 0
        ? .interpolatingSpring(stiffness: 150, damping: 17)
        : isSecond ? .default.speed(2) : .interpolatingSpring(stiffness: 200, damping: 15, initialVelocity: increasing ? 35 : 0)

      withAnimation(motionAware(animation)) {
        triggeredAction = triggering
      }
    }
  }

  func body(content: Content) -> some View {
    let actualOffsetX = controlledDragAmount?.wrappedValue ?? dragAmount
    let offsetXInterpolate = interpolatorBuilder([0, Self.firstActionThreshold], value: actualOffsetX)
    let offsetXNegativeInterpolate = interpolatorBuilder([0, -Self.firstActionThreshold], value: actualOffsetX)
    let actualOffset = controlledDragAmount != nil ? 0 : dragAmount

    content
      .overlay { Color.primary.opacity(pressed ? 0.1 : 0) }
      .offset(x: actualOffset)
      .background {
        if gestureActive, controlledIsSource, enableBG {
          HStack {
            SwipeUIBtn(info: infoRight(), secondActiveFunc: actionsSet.rightSecond.active, firstActiveFunc: actionsSet.rightFirst.active, entity: entity!)
              .scaleEffect(triggeredAction == .rightSecond ? 1.1 : triggeredAction == .rightFirst ? 1 : max(0.001, offsetXInterpolate([-0.9, 0.85], false)))
              .opacity(max(0, offsetXInterpolate([-0.9, 1], false)))
              .frame(width: actualOffsetX < 0 ? 10 : abs(actualOffsetX))
              .offset(x: -8)

            Spacer()

            SwipeUIBtn(info: infoLeft(), secondActiveFunc: actionsSet.leftSecond.active, firstActiveFunc: actionsSet.leftFirst.active, entity: entity!)
              .scaleEffect(triggeredAction == .leftSecond ? 1.1 : triggeredAction == .leftFirst ? 1 : max(0.001, offsetXNegativeInterpolate([-0.9, 0.85], false)))
              .opacity(max(0, offsetXNegativeInterpolate([-0.9, 1], false)))
              .frame(width: actualOffsetX > 0 ? 10 : abs(actualOffsetX))
              .offset(x: 8)
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .offset(y: offsetYAction)
          .allowsHitTesting(false)
          .transition(.identity)
        }
      }
      .onTapGesture {
        onTapAction?()
        if !skipAnimation {
          withAnimation(.easeIn(duration: 0.15)) {
            pressed = true
          }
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
        including: disabled ? .none : (gestureActive ? .all : .subviews),
      )
      .onChange(of: (controlledDragAmount?.wrappedValue ?? dragAmount)) { newValue in
        handleDragOffsetChange(newValue)
      }
      .sensoryFeedback(trigger: triggeredAction) { oldValue, newValue in
        if !Hap.enabled || newValue == .none && (controlledDragAmount?.wrappedValue ?? dragAmount) == 0 {
          return nil
        }
        return .impact(flexibility: newValue.rawValue > oldValue.rawValue ? .rigid : .soft)
      }
  }
}

struct SwipeUIBtn<T: GenericRedditEntityDataType, B: Hashable>: View, Equatable {
  static func == (lhs: SwipeUIBtn<T, B>, rhs: SwipeUIBtn<T, B>) -> Bool {
    lhs.entity == rhs.entity && lhs.info?.0 == rhs.info?.0 && lhs.info?.1 == rhs.info?.1 && lhs.info?.2 == rhs.info?.2 && lhs.info?.3 == rhs.info?.3
  }

  var info: (SwipeActionItem, SwipeActionItem, SwipeActionItem, Bool)?
  var secondActiveFunc: (GenericRedditEntity<T, B>) -> Bool
  var firstActiveFunc: (GenericRedditEntity<T, B>) -> Bool
  weak var entity: GenericRedditEntity<T, B>?

  var body: some View {
    if let info {
      let active = info.3 ? secondActiveFunc(entity!) : firstActiveFunc(entity!)
      Image(systemName: active ? info.0.active : info.0.normal)
        .contentTransition(.symbolEffect)
        .frame(36)
        .background(Circle().fill(Color.hex(active ? info.2.active : info.2.normal)))
        .foregroundStyle(Color.hex(active ? info.1.active : info.1.normal))
        .allowsHitTesting(false)
        .compositingGroup()
        .fontSize(16, .semibold)
    }
  }
}

extension View {
  func swipyUI(
    offsetYAction: CGFloat = 0,
    controlledDragAmount: Binding<CGFloat>? = nil,
    controlledIsSource: Bool = true,
    onTap: (() -> Void)? = nil,
    actionsSet: SwipeActionsSet,
    entity: GenericRedditEntity<some GenericRedditEntityDataType, some Hashable>,
    disabled: Bool = false,
    secondary: Bool = false,
    skipAnimation: Bool = false,
  ) -> some View {
    self.modifier(SwipeUI(
      offsetYAction: offsetYAction,
      controlledDragAmount: controlledDragAmount,
      controlledIsSource: controlledIsSource,
      onTapAction: onTap,
      actionsSet: actionsSet,
      entity: entity,
      disabled: disabled,
      skipAnimation: skipAnimation,
    ))
  }
}
