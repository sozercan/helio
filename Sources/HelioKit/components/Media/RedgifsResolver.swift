import Alamofire
import Foundation

actor RedgifsResolver {
  static let shared = RedgifsResolver()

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
    let task = Task<String?, Never> {
      try? await session.request("https://api.redgifs.com/v2/auth/temporary").validate().serializingDecodable(TokenResponse.self).value.token
    }
    tokenTask = task
    let value = await task.value
    tokenTask = nil
    if let value {
      token = (value, Date().addingTimeInterval(20 * 60 * 60))
    }
    return value
  }

  static func video(from response: GifResponse) -> (url: URL, size: CGSize)? {
    guard let raw = response.gif.urls.hd ?? response.gif.urls.sd, let url = URL(string: raw), url.scheme == "https" else { return nil }
    return (url, CGSize(width: response.gif.width ?? 0, height: response.gif.height ?? 0))
  }

  func video(id: String) async -> SharedVideo? {
    for attempt in 0 ..< 2 {
      guard let token = await validToken() else { return nil }
      let response = await session.request("https://api.redgifs.com/v2/gifs/\(id)", headers: ["Authorization": "Bearer \(token)"]).validate().serializingDecodable(GifResponse.self).response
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
