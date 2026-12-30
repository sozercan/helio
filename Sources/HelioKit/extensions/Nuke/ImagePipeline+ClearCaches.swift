import Nuke

extension ImagePipeline {
  func clearCaches() {
    cache.removeAll()
    (configuration.dataCache as? DataCache)?.flush()
  }
}
