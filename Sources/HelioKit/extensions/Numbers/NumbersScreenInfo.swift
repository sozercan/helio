import Foundation
import UIKit

extension Double {
  static var screenW: Double {
    WindowMetrics.current.size.width
  }

  static var screenH: Double {
    WindowMetrics.current.size.height
  }
}

extension CGFloat {
  static var screenW: CGFloat {
    WindowMetrics.current.size.width
  }

  static var screenH: CGFloat {
    WindowMetrics.current.size.height
  }

  static var screenScale: CGFloat {
    WindowMetrics.current.displayScale
  }
}
