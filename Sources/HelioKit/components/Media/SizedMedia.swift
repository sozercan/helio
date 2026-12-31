import Foundation
import HelioCore

struct SizedMedia: Equatable {
  static let acceptableSharpness = 0.8

  let url: URL
  let width: Double

  static func uncropped(_ options: [PreviewImg], of size: MediaSize?) -> [SizedMedia] {
    guard let size else { return [] }
    return options.compactMap { option in
      guard let url = option.url.flatMap({ loadableMediaURL($0.escape) }), let optionSize = MediaSize(width: option.width, height: option.height) else { return nil }
      let fullHeight = size.height(fittingWidth: optionSize.width)
      guard abs(optionSize.height - fullHeight) <= max(2, fullHeight * 0.02) else { return nil }
      return SizedMedia(url: url, width: optionSize.width)
    }
    .sorted { $0.width < $1.width }
  }

  static func width(filling cell: CGSize, size: MediaSize?) -> Double {
    guard let size else { return cell.width }
    return max(cell.width, cell.height * size.width / size.height)
  }

  static func width(fitting size: MediaSize?, contentWidth: Double, height: Double) -> Double {
    guard let size else { return contentWidth }
    return min(contentWidth, height * size.width / size.height)
  }
}

extension [SizedMedia] {
  func smallest(covering pixels: Double) -> SizedMedia? {
    guard pixels > 0 else { return nil }
    return first { $0.width >= pixels * SizedMedia.acceptableSharpness }
  }
}
