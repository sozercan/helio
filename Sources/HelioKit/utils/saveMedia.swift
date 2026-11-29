import Foundation
import Nuke
import Photos
import UIKit

enum MediaType {
  case image
  case video
}

func saveMedia(_ urlString: String, _ mediaType: MediaType, _ completion: ((Bool) -> Void)? = nil) {
  guard let url = URL(string: urlString) else { return }

  PHPhotoLibrary.shared().performChanges({
    switch mediaType {
    case .image:
      if let imageData = try? Data(contentsOf: url),
         let image = UIImage(data: imageData)
      {
        PHAssetChangeRequest.creationRequestForAsset(from: image)
      }
    case .video:
      PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
    }
  }) { saved, error in
    if saved {
      completion?(true)
      print("\(mediaType) saved successfully")
    } else if let error {
      completion?(false)
      print("Error saving \(mediaType): \(error)")
    } else {
      completion?(false)
      print("Unknown error occurred")
    }
  }
}

func downloadAndSaveImage(url: URL) async throws -> Data? {
  let image = try? await ImagePipeline.shared.image(for: url)
  if image != nil {
    return image!.jpegData(compressionQuality: 1.0)
  }

  return nil
}

func saveImages(_ urls: [URL]) async -> Int {
  var images: [UIImage] = []
  for url in urls {
    if let data = try? await downloadAndSaveImage(url: url), let image = UIImage(data: data) {
      images.append(image)
    }
  }
  guard !images.isEmpty else { return 0 }
  do {
    try await PHPhotoLibrary.shared().performChanges {
      for image in images {
        PHAssetChangeRequest.creationRequestForAsset(from: image)
      }
    }
    return images.count
  } catch {
    return 0
  }
}
