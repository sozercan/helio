import SwiftUI

private struct VeilModifier: ViewModifier {
  var veil: Sensitivity?
  var size: CGSize?
  var smallIcon: Bool = false
  @State private var revealed = false
  func body(content: Content) -> some View {
    if let veil {
      let blur = !revealed
      let squareSize: Double = size == nil ? 0 : min(size!.width, size!.height)
      content
        .frame(minHeight: 75)
        .opacity(blur ? 0.75 : 1)
        .blur(radius: blur ? 30 : 0)
        .allowsHitTesting(!blur)
        .accessibilityHidden(blur)
        .mask(RR(blur ? squareSize / 2 : 0, .black).frame(width: blur ? squareSize : size?.width, height: blur ? squareSize : size?.height).blur(radius: blur ? smallIcon ? 12 : 24 : 0))
        .scaleEffect(blur ? 0.95 : 1)
        .overlay {
          if blur {
            VeilOverlay(veil: veil, smallIcon: smallIcon)
              .transition(.scaleAndBlur)
              .highPriorityGesture(TapGesture().onEnded(reveal))
              .accessibilityElement(children: .ignore)
              .accessibilityLabel(veil.label)
              .accessibilityHint("Shows what's blurred")
              .accessibilityAddTraits(.isButton)
              .accessibilityAction(.default, reveal)
          }
        }
    } else {
      content
    }
  }

  private func reveal() {
    withAnimation(.spring) { revealed = true }
  }
}

private struct VeilOverlay: View, Equatable {
  var veil: Sensitivity
  var smallIcon: Bool = false
  var body: some View {
    VStack {
      Group {
        if smallIcon {
          Image(systemName: veil == .nsfw ? "18.circle" : "eye.slash")
        } else {
          Text(veil.label)
        }
      }
      .fontSize(smallIcon ? 21 : 15, .medium)
      .padding(.horizontal, smallIcon ? 3 : 8)
      .padding(.vertical, 3)
      .background(veil == .nsfw ? .red : .black, in: Capsule(style: .continuous))
      .foregroundStyle(.white)
      if !smallIcon {
        Text("Tap to unblur")
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .contentShape(Rectangle())
  }
}

extension View {
  func veiled(_ veil: Sensitivity?, smallIcon: Bool = false, size: CGSize? = nil) -> some View {
    modifier(VeilModifier(veil: veil, size: size, smallIcon: smallIcon))
  }
}
