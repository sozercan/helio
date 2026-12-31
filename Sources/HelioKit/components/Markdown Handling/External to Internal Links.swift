import Foundation
import HelioCore

class MarkdownUtil {
  private static func resolvedProcessingImageURL(id: String, mediaMetadata: [String: MediaMetadataItem?]?) -> String {
    if case let .some(item?) = mediaMetadata?[id] {
      if let gifURL = item.s?.gif?.escape, !gifURL.isEmpty {
        return gifURL
      }
      let isAnimated = item.e == "AnimatedImage" || item.m?.lowercased().contains("gif") == true || item.s?.mp4 != nil
      if isAnimated, let recovered = recoveredFailedGalleryImageURL(mediaID: id, itemMeta: item, thumbnail: nil) {
        return recovered.absoluteString
      }
      if let staticURL = item.s?.u?.escape, !staticURL.isEmpty {
        return staticURL
      }
      if let recovered = recoveredFailedGalleryImageURL(mediaID: id, itemMeta: item, thumbnail: nil) {
        return recovered.absoluteString
      }
      if let mime = item.m?.lowercased() {
        if mime.contains("png") {
          return "https://i.redd.it/\(id).png"
        }
        if mime.contains("gif") {
          return "https://i.redd.it/\(id).gif"
        }
        if mime.contains("webp") {
          return "https://i.redd.it/\(id).webp"
        }
      }
    }
    return "https://i.redd.it/\(id).jpeg"
  }

  private static func rewriteProcessingImagePlaceholders(
    in text: String,
    mediaMetadata: [String: MediaMetadataItem?]?,
  ) -> String {
    guard text.contains("Processing img "),
          let regex = try? NSRegularExpression(pattern: #"\*Processing img ([A-Za-z0-9]+)\.\.\.\*"#)
    else {
      return text
    }
    let nsText = text as NSString
    let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
    guard !matches.isEmpty else { return text }
    let mutable = NSMutableString(string: text)
    for match in matches.reversed() {
      let imageID = nsText.substring(with: match.range(at: 1))
      let resolvedURL = resolvedProcessingImageURL(id: imageID, mediaMetadata: mediaMetadata)
      mutable.replaceCharacters(in: match.range, with: "![image](\(resolvedURL))")
    }
    return mutable as String
  }

  static func formatForMarkdown(_ text: String, showSpoiler: Bool = false, mediaMetadata: [String: MediaMetadataItem?]? = nil) -> String {
    MarkdownText.formatForMarkdown(text, showSpoiler: showSpoiler) { masked in
      rewriteProcessingImagePlaceholders(in: masked, mediaMetadata: mediaMetadata)
    }
  }
}
