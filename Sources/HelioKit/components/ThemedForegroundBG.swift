import SwiftUI

struct ThemedForegroundBG: View, Equatable {
  let theme: ThemeForegroundBG
  var active = false
  var pressed = false
  var shiny: Gradient?
  var body: some View {
    ThemedForegroundRawBG(shape: Rectangle(), theme: theme, active: active, pressed: pressed, shiny: shiny)
  }
}

struct ThemedForegroundRawBG<S: Shape>: View, Equatable {
  static func == (lhs: ThemedForegroundRawBG, rhs: ThemedForegroundRawBG) -> Bool {
    lhs.theme == rhs.theme && lhs.active == rhs.active && lhs.pressed == rhs.pressed && lhs.shiny == rhs.shiny
  }

  var shape: S
  let theme: ThemeForegroundBG
  var active = false
  var pressed = false
  var shiny: Gradient?
  @Environment(\.themeSurface) private var surface
  @Environment(\.isInSidebar) private var isInSidebar
  @Environment(\.windowMetrics) private var windowMetrics
  var body: some View {
    let isWideLayout = windowMetrics.isWide
    let marksActive = active && (!isWideLayout || isInSidebar)
    ZStack {
      if let shiny {
        shape.helioShiny(shiny)
      } else {
        if theme.blurry {
          shape.fill(.bar)
        }
      }
      shape.fill(isWideLayout && isInSidebar && surface == .window ? .clear : theme.color(theme.blurry ? .base : surface.row))
      shape.fill(Color.primary.opacity(pressed || marksActive ? 0.1 : 0))
        .animation(active ? nil : .default.speed(2), value: active)
    }
    .if(isWideLayout && isInSidebar) { $0.clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)) }
  }
}
