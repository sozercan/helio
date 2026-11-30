import SwiftUI

struct ListBigBtn: View {
  var icon: String
  var iconColor: Color
  var label: String
  var selected = false
  var action: () -> Void

  @Environment(\.colorSchemeContrast) private var contrast

  private let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 0) {
        Image(systemName: icon)
          .fontSize(26, .semibold)
          .frame(height: 30, alignment: .leading)
        Spacer(minLength: 14)
        Text(label)
          .fontSize(19, .semibold)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
      .foregroundStyle(.white)
      .padding(.horizontal, 14)
      .padding(.vertical, 12)
      .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
      .background {
        shape
          .fill(iconColor.gradient)
          .brightness(contrast == .increased ? -0.25 : 0)
      }
      .overlay {
        if selected {
          shape.strokeBorder(.white.opacity(0.85), lineWidth: 2.5)
        }
      }
      .contentShape(shape)
    }
    .buttonStyle(ListBigBtnStyle())
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

private struct ListBigBtnStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .brightness(configuration.isPressed ? -0.08 : 0)
      .scaleEffect(configuration.isPressed ? 0.97 : 1)
      .animation(.snappy(duration: 0.15), value: configuration.isPressed)
  }
}
