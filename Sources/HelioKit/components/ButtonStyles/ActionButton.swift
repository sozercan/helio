import SwiftUI

struct SecondaryOutlinedActionButtonPrimitive: PrimitiveButtonStyle {
  var fullWidth = false
  func makeBody(configuration: Configuration) -> some View {
    Button(configuration)
      .buttonStyle(Style(fullWidth: fullWidth))
  }

  struct Style: ButtonStyle {
    var fullWidth: Bool
    func makeBody(configuration: Configuration) -> some View {
      configuration.label
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: fullWidth ? .infinity : nil)
        .background(Capsule().stroke(.primary, lineWidth: 1))
        .foregroundStyle(.primary)
        .fontSize(17, .medium)
        .opacity(configuration.isPressed ? 0.5 : 1)
        .contentShape(Capsule())
    }
  }
}

struct ActionButtonPrimitive: PrimitiveButtonStyle {
  var fullWidth = false
  var color: Color = .accentColor
  var textColor: Color?
  func makeBody(configuration: Configuration) -> some View {
    Button(configuration)
      .buttonStyle(Style(fullWidth: fullWidth, color: color, textColor: textColor))
  }

  struct Style: ButtonStyle {
    var fullWidth: Bool
    var color: Color = .accentColor
    var textColor: Color?
    func makeBody(configuration: Configuration) -> some View {
      configuration.label
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: fullWidth ? .infinity : nil)
        .background(color, in: Capsule())
        .foregroundStyle(textColor ?? color.antagonist())
        .fontSize(17, .medium)
        .opacity(configuration.isPressed ? 0.75 : 1)
        .contentShape(Capsule())
    }
  }
}

extension PrimitiveButtonStyle where Self == SecondaryOutlinedActionButtonPrimitive {
  static var actionOutlined: SecondaryOutlinedActionButtonPrimitive {
    SecondaryOutlinedActionButtonPrimitive()
  }
}

extension PrimitiveButtonStyle where Self == ActionButtonPrimitive {
  static var action: ActionButtonPrimitive {
    ActionButtonPrimitive()
  }

  static var actionSecondary: ActionButtonPrimitive {
    ActionButtonPrimitive(color: .acceptablePrimary, textColor: .primary)
  }
}
