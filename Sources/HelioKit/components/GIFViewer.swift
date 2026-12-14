import Gifu
import SwiftUI

public struct GIFImage: UIViewRepresentable {
  private let data: Data
  private let size: CGSize

  public init(data: Data, size: CGSize? = nil) {
    self.data = data
    self.size = size ?? .zero
  }

  public func makeUIView(context: Context) -> GIFImageView {
    let view = GIFImageView(frame: .init(origin: .zero, size: self.size))
    view.contentMode = .scaleAspectFill
    view.frame.size = self.size
    view.clipsToBounds = true
    view.translatesAutoresizingMaskIntoConstraints = false
    view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.setContentHuggingPriority(.required, for: .horizontal)
    view.setContentHuggingPriority(.required, for: .vertical)
    view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
    return view
  }

  public func updateUIView(_ view: GIFImageView, context: Context) {
    view.animate(withGIFData: data, loopCount: 0)
    view.frame.size = size
  }

  public static func dismantleUIView(
    _ uiView: GIFImageView,
    coordinator: Coordinator,
  ) {
    uiView.prepareForReuse()
  }
}
