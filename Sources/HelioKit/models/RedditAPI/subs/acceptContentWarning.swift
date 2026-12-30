import Alamofire
import Foundation
import os

struct ContentWarningForm: Equatable {
  let url: URL
  let fields: [String: String]

  private static let form = try? NSRegularExpression(pattern: #"(?is)(<form\b(?:[^>"']|"[^"]*"|'[^']*')*>)(.*?)</form>"#)
  private static let control = try? NSRegularExpression(pattern: #"(?is)<(?:input|button)\b(?:[^>"']|"[^"]*"|'[^']*')*>"#)

  init?(html: String, pageURL: URL, subreddit: String) {
    guard let form = Self.form else { return nil }
    let page = html as NSString
    for match in form.matches(in: html, range: NSRange(location: 0, length: page.length)) {
      let attributes = WebHTMLMetadata.attributes(ofTag: page.substring(with: match.range(at: 1)))
      let fields = Self.fields(in: page.substring(with: match.range(at: 2)))
      guard attributes["method"]?.lowercased() == "post",
            fields["accept"] == "yes",
            fields["sr_name"]?.lowercased() == subreddit.lowercased(),
            let target = Self.target(attributes["action"], on: pageURL)
      else { continue }
      url = target
      self.fields = fields
      return
    }
    return nil
  }

  private static func fields(in form: String) -> [String: String] {
    guard let control else { return [:] }
    var fields: [String: String] = [:]
    let text = form as NSString
    for match in control.matches(in: form, range: NSRange(location: 0, length: text.length)) {
      let attributes = WebHTMLMetadata.attributes(ofTag: text.substring(with: match.range))
      guard let name = attributes["name"] else { continue }
      let value = WebHTMLMetadata.decodeHTMLEntities(attributes["value"] ?? "")
      if attributes["type"]?.lowercased() == "hidden" || (name == "accept" && value == "yes") {
        fields[name] = value
      }
    }
    return fields
  }

  private static func target(_ action: String?, on pageURL: URL) -> URL? {
    guard let action, !action.isEmpty else { return pageURL }
    guard let url = URL(string: WebHTMLMetadata.decodeHTMLEntities(action), relativeTo: pageURL)?.absoluteURL,
          url.scheme == "https", url.host()?.lowercased() == pageURL.host()?.lowercased()
    else { return nil }
    return url
  }
}

@MainActor
final class AcceptedContentWarnings {
  static let shared = AcceptedContentWarnings()

  private struct Key: Hashable {
    let account: RedditCredential.AuthorizationID
    let subreddit: String
  }

  private var sent: Set<Key> = []

  func insert(_ subreddit: String, for account: ScreenAccount?) {
    guard let account else { return }
    sent.insert(Key(account: account.authorization, subreddit: subreddit.lowercased()))
  }

  func contains(_ subreddit: String, for account: ScreenAccount?) -> Bool {
    account.map { sent.contains(Key(account: $0.authorization, subreddit: subreddit.lowercased())) } ?? false
  }
}

extension RedditAPI {
  private static let contentWarningHost = "old.reddit.com"
  private static let contentWarningLogger = Logger(subsystem: "com.sertacozercan.helio", category: "ContentWarning")

  static func contentWarningURL(for subreddit: String) -> URL? {
    guard subreddit.wholeMatch(of: /[A-Za-z0-9_]{2,21}/) != nil,
          let destination = "https://\(contentWarningHost)/r/\(subreddit)/".addingPercentEncoding(withAllowedCharacters: .alphanumerics)
    else { return nil }
    return URL(string: "https://\(contentWarningHost)/gated?dest=\(destination)")
  }

  func acceptContentWarning(for subreddit: String, account: RedditCredential) async -> Result<Void, RequestFailure> {
    guard account.isWebSession, let pageURL = Self.contentWarningURL(for: subreddit) else { return .failure(.notSignedIn) }
    let result = await contentWarningAnswer(pageURL, account: account).flatMap { page -> Result<ContentWarningForm?, RequestFailure> in
      if let path = page.redirectPath {
        return Self.opens(path, subreddit) ? .success(nil) : .failure(.notSignedIn)
      }
      return ContentWarningForm(html: page.html, pageURL: pageURL, subreddit: subreddit).map { .success($0) } ?? .failure(.unreadable)
    }
    switch result {
    case let .failure(failure):
      Self.contentWarningLogger.error("Content warning page failed: \(failure.logKind, privacy: .public)")
      return .failure(failure)
    case .success(nil):
      return .success(())
    case let .success(form?):
      let sent = await contentWarningAnswer(form.url, method: .post, fields: form.fields, account: account).flatMap { answer -> Result<Void, RequestFailure> in
        guard let path = answer.redirectPath else {
          return (200 ..< 300).contains(answer.status) ? .success(()) : .failure(.status(answer.status))
        }
        return Self.opens(path, subreddit) ? .success(()) : .failure(.notSignedIn)
      }
      if case let .failure(failure) = sent {
        Self.contentWarningLogger.error("Accepting a content warning failed: \(failure.logKind, privacy: .public)")
      }
      return sent
    }
  }

  private static func opens(_ path: String, _ subreddit: String) -> Bool {
    let segments = path.lowercased().split(separator: "/")
    return segments.count >= 2 && segments[0] == "r" && segments[1] == subreddit.lowercased()
  }

  private struct ContentWarningAnswer {
    let status: Int
    let html: String
    let redirectPath: String?
  }

  private func contentWarningAnswer(_ url: URL, method: HTTPMethod = .get, fields: [String: String]? = nil, account: RedditCredential) async -> Result<ContentWarningAnswer, RequestFailure> {
    let authorization = account.authorizationID
    let host = RedditRateLimit.host(of: url.absoluteString)
    if let until = RedditRateLimit.shared.limitedUntil(account: account.id, authorization: authorization, host: host) {
      return .failure(.rateLimited(until: until))
    }
    guard var headers = await fetchRequestHeaders(account: account, webSessionAuth: .cookie(host: host), requestURL: url.absoluteString) else {
      return .failure(.notSignedIn)
    }
    if method == .post {
      headers["Origin"] = "https://\(host)"
    }
    let response = await session.request(url, method: method, parameters: fields, encoder: URLEncodedFormParameterEncoder(destination: .httpBody), headers: headers, requestModifier: { request in
      request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
      request.httpShouldHandleCookies = false
    })
    .redirect(using: .doNotFollow)
    .serializingData(emptyResponseCodes: Set(200 ..< 600))
    .response
    RedditRateLimit.shared.record(response.response, account: account.id, authorization: authorization)
    if let error = response.error {
      return .failure(RequestFailure(error))
    }
    guard let answer = response.response else { return .failure(.unreadable) }
    switch answer.statusCode {
    case 429:
      return .failure(.rateLimited(until: RedditRateLimit.shared.limitedUntil(account: account.id, authorization: authorization, host: host)))
    case 500...:
      return .failure(.status(answer.statusCode))
    case 300 ..< 400:
      let location = answer.value(forHTTPHeaderField: "Location").flatMap { URL(string: $0, relativeTo: url)?.absoluteURL }
      guard let location, let target = location.host()?.lowercased(), target == "reddit.com" || target.hasSuffix(".reddit.com") else {
        return .failure(.unreadable)
      }
      return .success(ContentWarningAnswer(status: answer.statusCode, html: "", redirectPath: location.path))
    default:
      return .success(ContentWarningAnswer(status: answer.statusCode, html: String(bytes: response.data ?? Data(), encoding: .utf8) ?? "", redirectPath: nil))
    }
  }
}
