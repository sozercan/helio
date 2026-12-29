import Foundation

extension Double {
  static var screenW: Double {
    WindowMetrics.current.size.width
  }
}

extension CGFloat {
  static var screenW: CGFloat {
    WindowMetrics.current.size.width
  }

  static var screenScale: CGFloat {
    WindowMetrics.current.displayScale
  }
}
