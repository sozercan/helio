struct PostSurface: Equatable, Sendable {
  let width: Double
  let windowHeight: Double
  var secondary = false
  var alwaysLarge = false

  var crosspostInRow: PostSurface {
    PostSurface(width: width, windowHeight: windowHeight, secondary: true, alwaysLarge: true)
  }

  var crosspostOnPage: PostSurface {
    PostSurface(width: width, windowHeight: windowHeight, secondary: true)
  }
}

extension PostSurface {
  init(window: WindowMetrics) {
    self.init(width: window.size.width, windowHeight: window.size.height)
  }
}
