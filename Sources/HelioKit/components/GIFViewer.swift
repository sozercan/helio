import Gifu
import SwiftUI

public struct GIFImage: UIViewRepresentable {
  private let data: Data
  private let size: CGSize

  public init(data: Data, size: CGSize? = nil) {
    self.data = data
    self.size = size ?? .zero
  }

  public func makeUIView(context: Context) -> OnScreenGIFView {
    let view = OnScreenGIFView(frame: .init(origin: .zero, size: self.size))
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

  public func updateUIView(_ view: OnScreenGIFView, context: Context) {
    view.isCovered = context.environment.lightBoxPresenter?.timeline != nil
    view.show(data)
    view.frame.size = size
  }

  public static func dismantleUIView(
    _ uiView: OnScreenGIFView,
    coordinator: Coordinator,
  ) {
    uiView.prepareForReuse()
  }
}

public final class OnScreenGIFView: UIImageView, GIFAnimatable {
  public lazy var animator: Animator? = Animator(withDelegate: self)
  private var data: Data?
  private var backgroundObserver: BackgroundObserver?

  var isCovered = false {
    didSet {
      if isCovered != oldValue {
        animateIfVisible(inBackground: isInBackground)
      }
    }
  }

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundObserver = BackgroundObserver(self) { [weak self] in self?.animateIfVisible(inBackground: $0) }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func show(_ data: Data) {
    guard data != self.data else { return }
    self.data = data
    prepareForAnimation(withGIFData: data)
    animateIfVisible(inBackground: isInBackground)
  }

  override public func display(_ layer: CALayer) {
    updateImageIfNeeded()
  }

  override public func didMoveToWindow() {
    super.didMoveToWindow()
    animateIfVisible(inBackground: isInBackground)
  }

  private func animateIfVisible(inBackground: Bool) {
    if window != nil, !isCovered, !inBackground {
      startAnimatingGIF()
    } else {
      stopAnimatingGIF()
    }
  }
}

@MainActor
final class BackgroundObserver: NSObject {
  private weak var view: UIView?
  private let onChange: (Bool) -> Void

  init(_ view: UIView, onChange: @escaping (Bool) -> Void) {
    self.view = view
    self.onChange = onChange
    super.init()
    let center = NotificationCenter.default
    center.addObserver(self, selector: #selector(didEnterBackground), name: UIScene.didEnterBackgroundNotification, object: nil)
    for name in [UIScene.willEnterForegroundNotification, UIScene.didActivateNotification] {
      center.addObserver(self, selector: #selector(didReturn), name: name, object: nil)
    }
  }

  @objc private func didEnterBackground(_ notification: Notification) {
    report(true, notification)
  }

  @objc private func didReturn(_ notification: Notification) {
    report(false, notification)
  }

  private func report(_ inBackground: Bool, _ notification: Notification) {
    if let window = view?.window, window.windowScene === notification.object as? UIScene {
      onChange(inBackground)
    }
  }
}

extension UIView {
  var isInBackground: Bool {
    window?.windowScene?.activationState == .background
  }
}
