import Nuke
import SwiftUI
import UIKit

@Observable
@MainActor
final class AccountTabAvatar {
  static let side: CGFloat = 26

  private(set) var image: UIImage?
  @ObservationIgnored private var loadedURL: URL?
  @ObservationIgnored private var generation = 0

  static var currentURL: URL? {
    let data = RedditCredentialsManager.profile.user?.data
    let raw = data?.snoovatar_img.flatMap { $0.isEmpty ? nil : $0 }
      ?? data?.icon_img.flatMap { $0.isEmpty ? nil : $0 }
      ?? RedditCredentialsManager.shared.selectedCredential?.profilePicture
    return raw.flatMap(rootURL)
  }

  func load(_ url: URL?) async {
    guard url != loadedURL else { return }
    loadedURL = url
    image = nil
    generation &+= 1
    let current = generation
    guard let url else { return }
    let source = try? await ImagePipeline.shared.image(for: ImageRequest(url: url))
    guard generation == current else { return }
    guard let source else {
      loadedURL = nil
      return
    }
    image = Self.circular(source, side: Self.side)
  }

  static func circular(_ source: UIImage, side: CGFloat) -> UIImage {
    let bounds = CGRect(x: 0, y: 0, width: side, height: side)
    let scale = max(side / max(source.size.width, 1), side / max(source.size.height, 1))
    let drawn = CGSize(width: source.size.width * scale, height: source.size.height * scale)
    return UIGraphicsImageRenderer(bounds: bounds).image { _ in
      UIBezierPath(ovalIn: bounds).addClip()
      source.draw(in: CGRect(x: (side - drawn.width) / 2, y: (side - drawn.height) / 2, width: drawn.width, height: drawn.height))
    }
    .withRenderingMode(.alwaysOriginal)
  }
}
