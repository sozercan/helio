import Foundation
import HelioCore
import Synchronization

final class RedditShareLinkResolver: Sendable {
  static let shared = RedditShareLinkResolver()

  private enum CacheEntry: Sendable {
    case resolved(URL)
    case failed(Date)
  }

  private let cache = Mutex<[URL: CacheEntry]>([:])
  private let failureTTL: TimeInterval = 60

  func resolve(_ shareURL: URL) async -> URL? {
    let now = Date()
    let cached: CacheEntry? = cache.withLock { store in
      guard let entry = store[shareURL] else { return nil }
      if case let .failed(at) = entry, now.timeIntervalSince(at) >= failureTTL {
        store.removeValue(forKey: shareURL)
        return nil
      }
      return entry
    }
    if case let .resolved(destination) = cached {
      return destination
    }
    if case .failed = cached {
      return nil
    }

    var request = URLRequest(url: shareURL)
    request.httpMethod = "HEAD"
    request.httpShouldHandleCookies = false
    request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")

    let configuration = URLSessionConfiguration.ephemeral
    let session = URLSession(configuration: configuration)
    defer { session.finishTasksAndInvalidate() }

    guard let (_, response) = try? await session.data(for: request),
          let finalURL = (response as? HTTPURLResponse)?.url,
          let host = finalURL.host?.lowercased(),
          host == "reddit.com" || host.hasSuffix(".reddit.com"),
          finalURL != shareURL,
          !isShareLinkDestination(finalURL)
    else {
      if !Task.isCancelled {
        let failedAt = Date()
        cache.withLock { $0[shareURL] = .failed(failedAt) }
      }
      return nil
    }
    cache.withLock { $0[shareURL] = .resolved(finalURL) }
    return finalURL
  }

  private func isShareLinkDestination(_ url: URL) -> Bool {
    if case .shareLink = parseRedditURL(url.absoluteString) {
      return true
    }
    return false
  }
}
