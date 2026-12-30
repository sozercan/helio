import SwiftUI
import UIKit
import VisionKit

@MainActor @Observable
final class LightBoxLiveText: ImageAnalysisInteractionDelegate {
  private weak var current: ImageAnalysisInteraction?
  private(set) var highlighted = false
  var available: Bool {
    current != nil
  }

  func attach(_ interaction: ImageAnalysisInteraction) {
    current = interaction
    interaction.delegate = self
    highlighted = interaction.selectableItemsHighlighted
  }

  func highlight() {
    guard let current else { return }
    current.isSupplementaryInterfaceHidden = false
    current.selectableItemsHighlighted = true
    highlighted = current.selectableItemsHighlighted
  }

  func interaction(_ interaction: ImageAnalysisInteraction, highlightSelectedItemsDidChange highlighted: Bool) {
    guard interaction === current else { return }
    self.highlighted = highlighted
    interaction.isSupplementaryInterfaceHidden = !highlighted
  }
}

@MainActor
final class LiveTextAnalyses {
  static let shared = LiveTextAnalyses()
  static let limit = 4

  private var unanswered = 0

  func run<Result>(_ analyze: @MainActor () async throws -> Result) async throws -> Result {
    try Task.checkCancellation()
    while unanswered >= Self.limit {
      try await Task.sleep(for: .milliseconds(100))
    }
    unanswered += 1
    defer { unanswered -= 1 }
    return try await analyze()
  }
}

extension EnvironmentValues {
  @Entry var lightBoxLiveText: LightBoxLiveText?
}

@MainActor
struct LiveTextInteraction: UIViewRepresentable {
  var image: Image
  var showOverlay: Bool
  @Environment(\.lightBoxLiveText) private var liveText

  func makeUIView(context: Context) -> LiveTextImageView {
    let imageView = LiveTextImageView()
    guard let image = ImageRenderer(content: image).uiImage else {
      imageView.image = UIImage(named: "emptyThumb")
      return imageView
    }
    imageView.image = image
    let interaction = imageView.analysisInteraction
    imageView.updateSupplementaryInterface(showOverlay: showOverlay, liveText: liveText, animated: false)
    imageView.addInteraction(interaction)
    imageView.contentMode = .scaleAspectFit

    imageView.analysis = Task {
      let configuration = ImageAnalyzer.Configuration([.text, .machineReadableCode])
      guard let analysis = try? await LiveTextAnalyses.shared.run({ try await ImageAnalyzer().analyze(image, configuration: configuration) }), interaction.view != nil else { return }
      interaction.preferredInteractionTypes = .automatic
      interaction.analysis = analysis
      if analysis.hasResults(for: .text) || analysis.hasResults(for: .machineReadableCode) {
        liveText?.attach(interaction)
      }
    }

    return imageView
  }

  func updateUIView(_ uiView: UIViewType, context: Context) {
    uiView.updateSupplementaryInterface(showOverlay: showOverlay, liveText: liveText, animated: true)
  }
}

class LiveTextImageView: UIImageView {
  let analysisInteraction = ImageAnalysisInteraction()
  var analysis: Task<Void, Never>?

  deinit {
    analysis?.cancel()
  }

  func updateSupplementaryInterface(showOverlay: Bool, liveText: LightBoxLiveText?, animated: Bool) {
    let hidden = !(liveText?.highlighted ?? showOverlay)
    if analysisInteraction.isSupplementaryInterfaceHidden != hidden {
      analysisInteraction.setSupplementaryInterfaceHidden(hidden, animated: animated)
    }
  }

  override var intrinsicContentSize: CGSize {
    window?.bounds.size ?? CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric)
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    invalidateIntrinsicContentSize()
  }
}
