import Alamofire
import Foundation

actor RedgifsResolver {
  static let shared = RedgifsResolver()

  private static let requestHeaders: HTTPHeaders = [
    "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
    "Referer": "https://www.redgifs.com/",
  ]

  enum FailureReason: Equatable, Sendable {
    case notFound
    case unavailableInRegion
    case imageOnly
    case transport
  }

  private struct TokenResponse: Decodable {
    let token: String
  }

  struct GifResponse: Decodable {
    struct Gif: Decodable {
      struct URLs: Decodable {
        let hd: String?
        let sd: String?
      }

      let urls: URLs
      let width: Double?
      let height: Double?
      let type: Int?
    }

    let gif: Gif
  }

  private let session: Session
  private var token: (value: String, expires: Date)?
  private var tokenTask: Task<String?, Never>?

  init(session: Session = AF) {
    self.session = session
  }

  private func validToken() async -> String? {
    if let token, token.expires > Date() {
      return token.value
    }
    if let tokenTask {
      return await tokenTask.value
    }
    let session = session
    let headers = Self.requestHeaders
    let task = Task<String?, Never> {
      try? await session.request("https://api.redgifs.com/v2/auth/temporary", headers: headers).validate().serializingDecodable(TokenResponse.self).value.token
    }
    tokenTask = task
    let value = await task.value
    tokenTask = nil
    if let value {
      token = (value, Date().addingTimeInterval(20 * 60 * 60))
    }
    return value
  }

  static func classifyFailure(statusCode: Int?, response: GifResponse?) -> FailureReason {
    if let statusCode {
      switch statusCode {
      case 404, 410:
        return .notFound
      case 451:
        return .unavailableInRegion
      default:
        break
      }
    }
    if response?.gif.type == 2 {
      return .imageOnly
    }
    return .transport
  }

  static func video(from response: GifResponse) -> (url: URL, size: CGSize)? {
    guard response.gif.type != 2,
          let raw = response.gif.urls.hd ?? response.gif.urls.sd,
          let url = URL(string: raw),
          url.scheme == "https"
    else { return nil }
    return (url, CGSize(width: response.gif.width ?? 0, height: response.gif.height ?? 0))
  }

  func video(id: String) async -> SharedVideo? {
    for attempt in 0 ..< 2 {
      guard let token = await validToken() else { return nil }
      var headers = Self.requestHeaders
      headers.add(name: "Authorization", value: "Bearer \(token)")
      let response = await session.request("https://api.redgifs.com/v2/gifs/\(id)", headers: headers).validate().serializingDecodable(GifResponse.self).response
      if response.response?.statusCode == 401, attempt == 0 {
        if self.token?.value == token {
          self.token = nil
        }
        continue
      }
      guard let value = response.value, let video = Self.video(from: value) else { return nil }
      return await MainActor.run { SharedVideo.get(url: video.url, size: video.size) }
    }
    return nil
  }
}
