import Foundation
import Nuke

final class OriginalImageDataCaching: ImagePipelineDelegate {
  func dataCache(for request: ImageRequest, pipeline: ImagePipeline) -> (any DataCaching)? {
    let cache = pipeline.configuration.dataCache
    guard let cache, request.processors.isEmpty, request.userInfo[.thumbnailKey] != nil else { return cache }
    var original = request
    original.userInfo[.thumbnailKey] = nil
    return OriginalDataCache(cache: cache, key: pipeline.cache.makeDataCacheKey(for: original))
  }
}

private struct OriginalDataCache: DataCaching {
  let cache: any DataCaching
  let key: String

  func cachedData(for _: String) -> Data? {
    cache.cachedData(for: key).flatMap { $0.isTruncatedImage ? nil : $0 }
  }

  func containsData(for _: String) -> Bool {
    cache.containsData(for: key)
  }

  func storeData(_: Data, for _: String) {}

  func removeData(for _: String) {
    cache.removeData(for: key)
  }

  func removeAll() {
    cache.removeAll()
  }
}

extension Data {
  var isTruncatedImage: Bool {
    if starts(with: [0xFF, 0xD8]) {
      return !suffix(2).elementsEqual([0xFF, 0xD9])
    }
    if starts(with: [0x89, 0x50, 0x4E, 0x47]) {
      return !suffix(8).elementsEqual([0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82])
    }
    return false
  }
}
