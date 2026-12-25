struct PostSurface: Equatable, Sendable {
  let width: Double
  let windowHeight: Double
  var capsMediaHeight = CachedDefaults[.PostLinkDefSettings].maxMediaHeightScreenPercentage.isCap
  var secondary = false
  var alwaysLarge = false

  var mediaHeightLimit: Double {
    capsMediaHeight && windowHeight > 0 ? windowHeight : .infinity
  }

  var crosspostInRow: PostSurface {
    PostSurface(width: width, windowHeight: windowHeight, capsMediaHeight: capsMediaHeight, secondary: true, alwaysLarge: true)
  }

  var crosspostOnPage: PostSurface {
    PostSurface(width: width, windowHeight: windowHeight, capsMediaHeight: capsMediaHeight, secondary: true)
  }
}

extension PostSurface {
  init(window: WindowMetrics) {
    self.init(width: window.size.width, windowHeight: window.size.height)
  }
}
