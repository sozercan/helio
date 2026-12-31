import Foundation
import HelioCore

enum AppURL: Equatable {
  case reddit(RedditURLType)
  case web(URL)
  case credential(appID: String, appSecret: String)
  case themeFile(URL)

  init?(_ url: URL) {
    if url.isFileURL {
      guard ["helio", "zip"].contains(url.pathExtension.lowercased()) else { return nil }
      self = .themeFile(url)
    } else if url.scheme?.lowercased() == RedditAPI.appURLScheme {
      self.init(appLink: url)
    } else {
      self.init(webLink: url)
    }
  }

  private init(webLink url: URL) {
    let target = parseRedditURL(url.absoluteString)
    self = target.webURL == nil ? .web(url) : .reddit(target)
  }

  private init?(appLink url: URL) {
    let query = url.queryParameters ?? [:]
    if let appSecret = query["appSecret"] {
      guard let appID = query["appID"] else { return nil }
      self = .credential(appID: appID, appSecret: appSecret)
      return
    }
    guard url.host() != RedditAPI.authRedirectHost else { return nil }

    let prefix = "\(RedditAPI.appURLScheme)://"
    guard url.absoluteString.lowercased().hasPrefix(prefix) else { return nil }
    let link = String(url.absoluteString.dropFirst(prefix.count))
    let isWebLink = link.hasPrefix("http://") || link.hasPrefix("https://")
    let route = parseRedditURL("https://www.reddit.com/\(link)")
    if !isWebLink, route.webURL != nil {
      self = .reddit(route)
    } else if let webLink = URL(string: isWebLink ? link : "https://\(link)"), webLink.host()?.isEmpty == false {
      self.init(webLink: webLink)
    } else {
      return nil
    }
  }
}
