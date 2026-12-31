import HelioCore

enum Caches {
  static let streamable = ExpiringCache<StreamableCached>(countLimit: 100)
}
