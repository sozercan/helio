import SwiftUI

struct LabeledSlider: View {
  var label: String
  @Binding var value: CGFloat
  var range: ClosedRange<CGFloat>
  var step: CGFloat = 1
  var disablePadding = false
  var body: some View {
    let shown = step == 1 ? Int(value).description : String(format: "%.2f", value)
    VStack(spacing: 10) {
      HStack {
        Text(label)
        Spacer()
        Text(shown)
          .foregroundStyle(Color.secondaryText)
      }
      .accessibilityHidden(true)
      HStack {
        Text(Int(range.lowerBound).description)
          .fontSize(15)
          .accessibilityHidden(true)
        Slider(value: $value, in: range, step: step) { Text(label) }
          .accessibilityValue(shown)
        Text(Int(range.upperBound).description)
          .fontSize(15)
          .accessibilityHidden(true)
      }
    }
    .padding(.horizontal, disablePadding ? 0 : 16)
  }
}
