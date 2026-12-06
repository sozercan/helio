import Foundation
import ImageIO
import Nuke
import Photos
import UIKit
import UniformTypeIdentifiers

enum MediaType {
  case image
  case video
}

enum OriginalMediaFormat {
  static func detectedUTType(for data: Data, fallbackURL: URL? = nil) -> UTType? {
    if let source = CGImageSourceCreateWithData(data as CFData, nil),
       let identifier = CGImageSourceGetType(source) as String?,
       let type = UTType(identifier)
    {
      return type
    }
    if let ext = fallbackURL?.pathExtension, !ext.isEmpty {
      return UTType(filenameExtension: ext)
    }
    return nil
  }

  static func fileExtension(for data: Data, fallbackURL: URL? = nil) -> String {
    if let ext = detectedUTType(for: data, fallbackURL: fallbackURL)?.preferredFilenameExtension, !ext.isEmpty {
      return ext
    }
    return "jpg"
  }
}

func saveImage(_ url: URL) async -> Bool {
  await saveImages([url]) == 1
}

func saveMedia(_ urlString: String, _ mediaType: MediaType, _ completion: ((Bool) -> Void)? = nil) {
  guard let url = URL(string: urlString) else {
    completion?(false)
    return
  }

  switch mediaType {
  case .image:
    Task {
      let saved = await saveImage(url)
      await MainActor.run {
        completion?(saved)
      }
    }
  case .video:
    Task {
      let saved: Bool
      do {
        try await PHPhotoLibrary.shared().performChanges {
          PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
        saved = true
      } catch {
        saved = false
      }
      await MainActor.run {
        completion?(saved)
      }
    }
  }
}

func downloadOriginalImageData(url: URL) async -> Data? {
  guard let (data, _) = try? await ImagePipeline.shared.data(for: ImageRequest(url: url)),
        CGImageSourceCreateWithData(data as CFData, nil) != nil
  else {
    return nil
  }
  return data
}

func writeTemporaryShareFile(data: Data, sourceURL: URL) -> URL? {
  let ext = OriginalMediaFormat.fileExtension(for: data, fallbackURL: sourceURL)
  let fileURL = FileManager.default.temporaryDirectory
    .appendingPathComponent("helio-share-\(UUID().uuidString)")
    .appendingPathExtension(ext)
  do {
    try data.write(to: fileURL, options: .atomic)
    return fileURL
  } catch {
    return nil
  }
}

func saveImages(_ urls: [URL]) async -> Int {
  var originals: [(data: Data, typeIdentifier: String?)] = []
  for url in urls {
    if let data = await downloadOriginalImageData(url: url) {
      let typeID = OriginalMediaFormat.detectedUTType(for: data, fallbackURL: url)?.identifier
      originals.append((data, typeID))
    }
  }
  guard !originals.isEmpty, originals.count == urls.count else { return 0 }
  do {
    try await PHPhotoLibrary.shared().performChanges {
      for item in originals {
        let options = PHAssetResourceCreationOptions()
        if let typeIdentifier = item.typeIdentifier {
          options.uniformTypeIdentifier = typeIdentifier
        }
        PHAssetCreationRequest.forAsset().addResource(with: .photo, data: item.data, options: options)
      }
    }
    return originals.count
  } catch {
    return 0
  }
}
