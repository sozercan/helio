import Foundation

extension CGSize {
  static var screenSize: CGSize {
    WindowMetrics.current.size
  }
}
