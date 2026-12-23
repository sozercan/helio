import Alamofire
import Foundation
import UIKit

extension RedditAPI {
  enum SubmitKind: String, CaseIterable, Identifiable {
    case text = "self"
    case link
    case image

    var id: Self {
      self
    }

    var title: String {
      switch self {
      case .text: String(localized: "Text")
      case .link: String(localized: "Link")
      case .image: String(localized: "Image")
      }
    }

    var systemImage: String {
      switch self {
      case .text: "text.alignleft"
      case .link: "link"
      case .image: "photo"
      }
    }
  }

  struct Submission: Equatable {
    enum Body: Equatable {
      case text(String)
      case link(String)
      case image(Data)
    }

    var subreddit: String
    var title: String
    var body: Body
    var flair: LinkFlair?
    var nsfw = false
    var spoiler = false
    var sendReplies = true
  }

  enum SubmitResult: Equatable {
    case posted(id: String?, url: URL?)
    case processing(URL)
    case rejected(String)
    case uploadFailed
    case failed
  }

  struct LinkFlair: Decodable, Identifiable, Hashable {
    let id: String
    let text: String?
  }

  func fetchLinkFlairs(_ subreddit: String, account: RedditCredential) async -> [LinkFlair]? {
    switch await doRequest("\(RedditAPI.redditApiURLBase)/r/\(subreddit)/api/link_flair_v2", method: .get, decodable: [LinkFlair].self, account: account) {
    case let .success(flairs): flairs
    case .failure: nil
    }
  }

  struct SubmitPayload: Encodable {
    var api_type = "json"
    let sr: String
    let kind: String
    let title: String
    let text: String?
    let url: String?
    let flair_id: String?
    let flair_text: String?
    let nsfw: Bool
    let spoiler: Bool
    let sendreplies: Bool
    var resubmit = true
    var raw_json = 1

    fileprivate init(_ submission: Submission, kind: SubmitKind, text: String? = nil, url: String? = nil) {
      sr = submission.subreddit
      self.kind = kind.rawValue
      title = submission.title
      self.text = text
      self.url = url
      flair_id = submission.flair?.id
      flair_text = submission.flair?.text
      nsfw = submission.nsfw
      spoiler = submission.spoiler
      sendreplies = submission.sendReplies
    }
  }

  struct SubmitResponse: Decodable {
    struct Body: Decodable {
      struct Data: Decodable {
        let id: String?
        let url: String?
        let websocket_url: String?
      }

      let errors: [[String?]]?
      let data: Data?
    }

    let json: Body?

    var errorMessage: String? {
      RedditJSONResponse(json: json.map { .init(errors: $0.errors) }).errorMessage
    }
  }

  func submit(_ submission: Submission, account: RedditCredential) async -> SubmitResult {
    let payload: SubmitPayload
    switch submission.body {
    case let .text(text):
      payload = SubmitPayload(submission, kind: .text, text: text)
    case let .link(url):
      payload = SubmitPayload(submission, kind: .link, url: url)
    case let .image(data):
      guard let url = await uploadImage(data, account: account) else { return .uploadFailed }
      payload = SubmitPayload(submission, kind: .image, url: url)
    }
    switch await doRequest("\(RedditAPI.redditApiURLBase)/api/submit", method: .post, params: payload, decodable: SubmitResponse.self, account: account, attempt: Self.withoutTransientRetries) {
    case let .success(response):
      if let message = response.errorMessage {
        return .rejected(message)
      }
      if response.json?.data?.id == nil, let socket = response.json?.data?.websocket_url.flatMap(URL.init(string:)), Self.isRedditMediaSocket(socket) {
        return .processing(socket)
      }
      return Self.postedResult(id: response.json?.data?.id, url: response.json?.data?.url)
    case .failure:
      return .failed
    }
  }

  static func postedResult(id: String?, url: String?) -> SubmitResult {
    let id = id.flatMap { $0.isEmpty ? nil : $0 }
    let url = url.flatMap(URL.init(string:))
    guard id != nil || url != nil else { return .failed }
    return .posted(id: id, url: url)
  }

  enum MediaPostOutcome: Equatable {
    case posted(URL?)
    case failed
    case connectionLost
    case timedOut
  }

  static func isRedditMediaSocket(_ url: URL) -> Bool {
    guard url.scheme == "wss", let host = url.host()?.lowercased() else { return false }
    return host == "redditmedia.com" || host.hasSuffix(".redditmedia.com")
  }

  static func mediaPostOutcome(from message: String) -> MediaPostOutcome? {
    struct Event: Decodable {
      struct Payload: Decodable {
        let redirect: String?
      }

      let type: String
      let payload: Payload?
    }
    guard let event = try? JSONDecoder().decode(Event.self, from: Data(message.utf8)) else { return nil }
    switch event.type {
    case "success": return .posted(event.payload?.redirect.flatMap(URL.init(string:)))
    case "failed": return .failed
    default: return nil
    }
  }

  func waitForMediaPost(_ socket: URL, timeout: Duration = .seconds(30)) async -> MediaPostOutcome {
    guard Self.isRedditMediaSocket(socket) else { return .failed }
    let task = URLSession.shared.webSocketTask(with: socket)
    task.resume()
    defer { task.cancel(with: .goingAway, reason: nil) }
    return await withTaskGroup(of: MediaPostOutcome.self) { group in
      group.addTask {
        while !Task.isCancelled {
          guard let message = try? await task.receive() else { return .connectionLost }
          if case let .string(text) = message, let outcome = Self.mediaPostOutcome(from: text) {
            return outcome
          }
        }
        return .timedOut
      }
      group.addTask {
        try? await Task.sleep(for: timeout)
        task.cancel(with: .goingAway, reason: nil)
        return .timedOut
      }
      let outcome = await group.next() ?? .timedOut
      task.cancel(with: .goingAway, reason: nil)
      group.cancelAll()
      return outcome
    }
  }

  struct MediaLease: Decodable {
    struct Args: Decodable {
      struct Field: Decodable {
        let name: String
        let value: String
      }

      let action: String
      let fields: [Field]
    }

    let args: Args

    var uploadURL: URL? {
      URL(string: args.action.hasPrefix("//") ? "https:\(args.action)" : args.action)
    }

    var mediaURL: String? {
      guard let uploadURL, let key = args.fields.first(where: { $0.name == "key" })?.value else { return nil }
      return uploadURL.appending(path: key).absoluteString
    }
  }

  struct MediaLeasePayload: Encodable {
    let filepath: String
    let mimetype: String
  }

  struct PreparedUploadImage: Equatable {
    let data: Data
    let filename: String
    let mimeType: String
  }

  static func prepareUploadImage(_ rawData: Data) -> PreparedUploadImage? {
    if OriginalMediaFormat.detectedUTType(for: rawData) == .gif {
      return PreparedUploadImage(data: rawData, filename: "image.gif", mimeType: "image/gif")
    }
    guard let jpeg = UIImage(data: rawData)?.jpegData(compressionQuality: 0.9) else { return nil }
    return PreparedUploadImage(data: jpeg, filename: "image.jpg", mimeType: "image/jpeg")
  }

  func uploadImage(_ data: Data, account: RedditCredential) async -> String? {
    let isGIF = OriginalMediaFormat.detectedUTType(for: data) == .gif
    let filename = isGIF ? "image.gif" : "image.jpg"
    let mimeType = isGIF ? "image/gif" : "image/jpeg"
    let payload = MediaLeasePayload(filepath: filename, mimetype: mimeType)
    guard case let .success(lease) = await doRequest("\(RedditAPI.redditApiURLBase)/api/media/asset.json", method: .post, params: payload, decodable: MediaLease.self, account: account),
          let uploadURL = lease.uploadURL, let mediaURL = lease.mediaURL, Self.isRedditUploadHost(uploadURL)
    else { return nil }
    let response = await session.upload(multipartFormData: { form in
      for field in lease.args.fields {
        form.append(Data(field.value.utf8), withName: field.name)
      }
      form.append(data, withName: "file", fileName: filename, mimeType: mimeType)
    }, to: uploadURL).validate().serializingData().response
    return response.error == nil ? mediaURL : nil
  }

  static func isRedditUploadHost(_ url: URL) -> Bool {
    guard url.scheme == "https", let host = url.host()?.lowercased() else { return false }
    return host.hasPrefix("reddit-uploaded-media.") && host.hasSuffix(".amazonaws.com")
  }
}
