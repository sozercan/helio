import SwiftUI

struct PostSurface: Equatable, Sendable {
  let width: Double
  let windowHeight: Double
  var displayScale: Double = CGFloat.screenScale
  var capsMediaHeight = CachedDefaults[.PostLinkDefSettings].maxMediaHeightScreenPercentage.isCap
  var secondary = false
  var alwaysLarge = false
  var posture: DuoPosture?

  var mediaHeightLimit: Double {
    capsMediaHeight && windowHeight > 0 ? windowHeight : .infinity
  }

  var crosspostInRow: PostSurface {
    PostSurface(width: width, windowHeight: windowHeight, displayScale: displayScale, capsMediaHeight: capsMediaHeight, secondary: true, alwaysLarge: true)
  }

  var crosspostOnPage: PostSurface {
    PostSurface(width: width, windowHeight: windowHeight, displayScale: displayScale, capsMediaHeight: capsMediaHeight, secondary: true)
  }
}

extension PostSurface {
  init(window: WindowMetrics) {
    self.init(width: window.size.width, windowHeight: window.size.height, displayScale: window.displayScale)
  }
}
