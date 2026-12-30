import SwiftUI

struct MasterButton: View {
  let icon: String
  let label: String
  let action: () -> Void

  private let height: CGFloat = 48
  private let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

  var body: some View {
    HStack {
      Image(systemName: icon).contentTransition(.symbolEffect)
      Text(label).fixedSize(horizontal: true, vertical: false)
    }
    .fontSize(16, .semibold, design: .rounded)
    .padding(.horizontal, 15)
    .foregroundStyle(.white)
    .frame(maxWidth: .infinity)
    .frame(height: height)
    .background(Color.blue, in: shape)
    .clipShape(shape)
    .contentShape(shape)
    .highPriorityGesture(TapGesture().onEnded { action() })
    .accessibleButton(action)
  }
}
