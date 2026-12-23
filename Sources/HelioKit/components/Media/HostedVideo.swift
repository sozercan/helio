import Alamofire
import Foundation

struct HostedVideo: Equatable {
  enum Provider: Equatable {
    case streamable, redgifs
  }

  enum FailureReason: Equatable, Sendable {
    case notFound
    case unavailableInRegion
    case imageOnly
    case processing
    case transport

    var isTemporary: Bool {
      self == .transport || self == .processing
    }
  }

  enum Resolution {
    case video(SharedVideo)
    case failed(FailureReason)
  }

  enum State: Equatable {
    case unresolved
    case resolving
    case ready(SharedVideo)
    case failed(FailureReason, at: Date)
  }

  static let retryInterval: TimeInterval = 15

  let provider: Provider
  let shortCode: String
  let pageURL: URL
  var state: State

  init(_ provider: Provider, shortCode: String, pageURL: URL) {
    self.provider = provider
    self.shortCode = shortCode
    self.pageURL = pageURL
    let cached = Caches.streamable.get(key: Self.cacheKey(provider, shortCode))
    state = cached.map { .ready(SharedVideo.get(url: $0.url, size: $0.size)) } ?? .unresolved
  }

  private static func cacheKey(_ provider: Provider, _ shortCode: String) -> String {
    provider == .redgifs ? "redgifs:\(shortCode)" : shortCode
  }

  var cacheKey: String {
    Self.cacheKey(provider, shortCode)
  }

  func shouldResolve(at now: Date = .now) -> Bool {
    switch state {
    case .unresolved: true
    case .resolving, .ready: false
    case let .failed(reason, failedAt): reason.isTemporary && now.timeIntervalSince(failedAt) >= Self.retryInterval
    }
  }

  func resolve() async -> Resolution {
    switch provider {
    case .redgifs: await RedgifsResolver.shared.resolve(id: shortCode)
    case .streamable: await resolveStreamable()
    }
  }

  private func resolveStreamable() async -> Resolution {
    guard !shortCode.isEmpty else { return .failed(.notFound) }
    let response = await AF.request(
      "https://api.streamable.com/videos/\(shortCode)",
    ).validate().serializingDecodable(StreamableAPIResponse.self).response
    guard let value = response.value else {
      return .failed(RedgifsResolver.classifyFailure(statusCode: response.response?.statusCode, response: nil))
    }
    guard let playable = value.playableVideo else { return .failed(.processing) }
    return .video(SharedVideo.get(url: playable.url, size: playable.size))
  }

  static func streamableShortCode(from urlString: String) -> String {
    guard let components = URLComponents(string: urlString) else {
      return String(urlString[urlString.index(urlString.lastIndex(of: "/") ?? urlString.startIndex, offsetBy: 1)...])
    }
    var parts = components.path.split(separator: "/").map(String.init)
    let ignoredPrefixes: Set = ["e", "o", "s", "edit", "m"]
    while let first = parts.first, ignoredPrefixes.contains(first.lowercased()), parts.count > 1 {
      parts.removeFirst()
    }
    if let candidate = parts.first {
      let withoutExt = (candidate as NSString).deletingPathExtension
      if !withoutExt.isEmpty {
        return withoutExt
      }
    }
    return ""
  }

  static func redgifsID(from urlString: String) -> String? {
    guard let url = URL(string: urlString), let host = url.host()?.lowercased(), host == "redgifs.com" || host.hasSuffix(".redgifs.com") else { return nil }
    var parts = url.pathComponents.filter { $0 != "/" }
    if parts.count > 1, parts[0].count == 2, parts[0].allSatisfy(\.isLetter) {
      parts.removeFirst()
    }
    let raw: String? = switch parts.first?.lowercased() {
    case "watch", "ifr":
      parts.count > 1 ? parts[1] : nil
    case "i":
      parts.count > 1 ? (parts[1] as NSString).deletingPathExtension : nil
    case "gifs":
      if parts.count > 2, parts[1].lowercased() == "detail" {
        parts[2]
      } else {
        nil
      }
    default:
      parts.count == 1 && !parts[0].contains(".") ? parts[0] : nil
    }
    guard let raw, !raw.isEmpty else { return nil }
    let leadingID = raw.split(separator: "-", maxSplits: 1).first.map(String.init) ?? raw
    guard !leadingID.isEmpty, leadingID.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
    return leadingID.lowercased()
  }
}
