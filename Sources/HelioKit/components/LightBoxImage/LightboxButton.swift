import SwiftUI

struct LightBoxButton: View {
  @Environment(\.controlSize) private var controlSize
  @State private var pressed = false
  var icon: String
  var label: LocalizedStringKey
  var action: (() -> Void)?
  var disabled = false
  var body: some View {
    let size: CGFloat = controlSize == .small ? 44 : 56
    Button {
      if !disabled {
        withAnimation(.interpolatingSpring(stiffness: 250, damping: 15)) { pressed = true }
        action?()
        pressed.toggle()
      }
    } label: {
      Image(systemName: icon)
        .fontSize(20)
        .frame(width: size, height: size)
        .background(Circle().fill(.secondary.opacity(pressed ? 0.15 : 0)))
        .contentShape(Circle())
        .scaleEffect(pressed ? 0.95 : 1)
    }
    .buttonStyle(.plain)
    .hoverEffect(.highlight)
    .accessibilityLabel(label)
    .transition(.scaleAndBlur)
    .id(icon)
  }
}
