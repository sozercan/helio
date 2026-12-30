import Foundation

private let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "bmp", "tiff", "webp", "svg", "svgz", "ico"]

func isImageUrl(_ url: URL) -> Bool {
  guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else { return false }
  return imageExtensions.contains(url.pathExtension.lowercased())
}
