import CoreGraphics

struct MediaSize: Equatable {
  static let square = MediaSize(knownWidth: 1, height: 1)
  static let widescreen = MediaSize(knownWidth: 16, height: 9)

  let width: CGFloat
  let height: CGFloat

  private init(knownWidth width: CGFloat, height: CGFloat) {
    self.width = width
    self.height = height
  }

  init?(width: Double?, height: Double?) {
    guard let width, let height, width > 0, height > 0 else { return nil }
    self.init(knownWidth: width, height: height)
  }

  init?(width: Int?, height: Int?) {
    self.init(width: width.map { Double($0) }, height: height.map { Double($0) })
  }

  init?(_ size: CGSize) {
    self.init(width: Double(size.width), height: Double(size.height))
  }

  var cgSize: CGSize {
    CGSize(width: width, height: height)
  }

  func height(fittingWidth: CGFloat) -> CGFloat {
    fittingWidth * height / width
  }
}
