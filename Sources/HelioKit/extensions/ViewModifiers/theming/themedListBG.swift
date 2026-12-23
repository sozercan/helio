import SwiftUI

struct ThemedListBGModifier: ViewModifier {
  var bg: ThemeBG
  var disable = false
  var keepSystemBackground = false

  @Environment(\.colorScheme) private var cs
  @Environment(\.themeSurface) private var surface
  @State private var uiImage: UIImage?

  func updateImg(_ bg: ThemeBG, _ cs: ColorScheme) {
    uiImage = returnImg(bg: bg, cs: cs)
  }

  func body(content: Content) -> some View {
    content
      .scrollContentBackground(disable && keepSystemBackground ? .automatic : .hidden)
      .onAppear {
        updateImg(bg, cs)
      }
      .onChange(of: bg) { _, val in
        updateImg(val, cs)
      }
      .onChange(of: cs) { _, val in
        updateImg(bg, val)
      }
      .background {
        if let uiImage, !disable {
          GeometryReader { geo in
            Image(uiImage: uiImage)
              .antialiased(true).resizable().scaledToFill()
              .saturation(surface == .window ? 1 : 0.75)
              .contrast(surface == .window ? 1 : 0.6)
              .brightness(surface == .sheet && cs == .dark ? 0.25 : 0)
              .frame(width: geo.size.width, height: geo.size.height)
          }.edgesIgnoringSafeArea(.all).allowsHitTesting(false)
        }
      }
      .background {
        if !disable, uiImage == nil {
          GeometryReader { geo in
            returnColor(bg: bg, tone: surface.page)
              .frame(width: geo.size.width, height: geo.size.height)
          }.edgesIgnoringSafeArea(.all).allowsHitTesting(false)
        }
      }
  }
}

extension View {
  func themedListBG(_ bg: ThemeBG, disable: Bool = false, keepSystemBackground: Bool = false) -> some View {
    self.modifier(ThemedListBGModifier(bg: bg, disable: disable, keepSystemBackground: keepSystemBackground))
  }
}

private func returnColor(bg: ThemeBG, tone: ThemeTone) -> Color {
  switch bg {
  case let .color(color):
    color(tone)
  default:
    Color.clear
  }
}

private func returnImg(bg: ThemeBG, cs: ColorScheme) -> UIImage? {
  switch bg {
  case let .img(img):
    UIImage(contentsOfFile: img.cs(cs).url.path)
  default:
    nil
  }
}
