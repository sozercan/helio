import Foundation

package enum RedditURLType: Equatable, Hashable {
  case post(id: String, subreddit: String?)
  case comment(id: String, postID: String, subreddit: String?)
  case subreddit(name: String)
  case user(username: String)
  case shareLink(url: URL)
  case youtube(videoId: String)
  case other
}

package func unwrapRedirectWrapperURL(_ rawUrlString: String) -> String {
  guard let components = URLComponents(string: rawUrlString),
        let host = components.host?.lowercased()
  else {
    return rawUrlString
  }

  let queryItems = components.queryItems ?? []

  if host == "google.com" || host.hasSuffix(".google.com") || host.contains(".google.") {
    if components.path == "/url",
       let target = queryItems.first(where: { $0.name == "q" || $0.name == "url" })?.value,
       target.hasPrefix("http://") || target.hasPrefix("https://")
    {
      return target
    }
    let path = components.percentEncodedPath
    if path.hasPrefix("/amp/s/") {
      return "https://" + String(path.dropFirst("/amp/s/".count))
    }
    if path.hasPrefix("/amp/") {
      return "https://" + String(path.dropFirst("/amp/".count))
    }
  }

  if host == "duckduckgo.com" || host.hasSuffix(".duckduckgo.com"),
     components.path == "/l/",
     let target = queryItems.first(where: { $0.name == "uddg" })?.value,
     target.hasPrefix("http://") || target.hasPrefix("https://")
  {
    return target
  }

  if host == "bing.com" || host.hasSuffix(".bing.com"),
     components.path.hasPrefix("/ck/a"),
     let encoded = queryItems.first(where: { $0.name == "u" })?.value,
     encoded.hasPrefix("a1")
  {
    let base64 = String(encoded.dropFirst(2))
      .replacingOccurrences(of: "-", with: "+")
      .replacingOccurrences(of: "_", with: "/")
    let padded = base64 + String(repeating: "=", count: (4 - base64.count % 4) % 4)
    if let data = Data(base64Encoded: padded),
       let decoded = String(data: data, encoding: .utf8),
       decoded.hasPrefix("http://") || decoded.hasPrefix("https://")
    {
      return decoded
    }
  }

  if host == "click.redditmail.com",
     components.percentEncodedPath.hasPrefix("/CL0/")
  {
    let remainder = String(components.percentEncodedPath.dropFirst("/CL0/".count))
    let encodedTarget = remainder.firstIndex(of: "/").map { String(remainder[..<$0]) } ?? remainder
    if let decoded = encodedTarget.removingPercentEncoding,
       decoded.hasPrefix("http://") || decoded.hasPrefix("https://")
    {
      return decoded
    }
  }

  return rawUrlString
}

private func canonicalRedditShareURL(pathComponents: [String], query: String?) -> URL? {
  var components = URLComponents()
  components.scheme = "https"
  components.host = "www.reddit.com"
  components.path = "/" + pathComponents.joined(separator: "/")
  components.percentEncodedQuery = query
  return components.url
}

private func isRedditHost(_ host: String) -> Bool {
  let lower = host.lowercased()
  return lower == "reddit.com" || lower.hasSuffix(".reddit.com")
}

private func parseRedditHostURL(pathComponents: [String], query: String?) -> RedditURLType {
  if pathComponents.count >= 2, pathComponents[0].lowercased() == "gallery" {
    let postID = pathComponents[1]
    if !postID.isEmpty, postID.allSatisfy({ $0.isLetter || $0.isNumber }) {
      return .post(id: postID, subreddit: nil)
    }
  }

  if pathComponents.count >= 2, pathComponents[0].lowercased() == "comments" {
    let postID = pathComponents[1]
    return pathComponents.count >= 4
      ? .comment(id: pathComponents[3], postID: postID, subreddit: nil)
      : .post(id: postID, subreddit: nil)
  }

  guard pathComponents.count > 1 else { return .other }
  switch pathComponents[0].lowercased() {
  case "r":
    return parseSubredditPath(pathComponents: pathComponents, query: query)
  case "user", "u":
    if pathComponents.count >= 4, pathComponents[2].lowercased() == "s",
       let shareURL = canonicalRedditShareURL(pathComponents: pathComponents, query: query)
    {
      return .shareLink(url: shareURL)
    }
    if pathComponents.count >= 4, pathComponents[2].lowercased() == "comments" {
      let postID = pathComponents[3]
      let profile = SubredditName(profileOf: pathComponents[1]).name
      return pathComponents.count >= 6
        ? .comment(id: pathComponents[5], postID: postID, subreddit: profile)
        : .post(id: postID, subreddit: profile)
    }
    return .user(username: pathComponents[1])
  default:
    return .other
  }
}

private func parseSubredditPath(pathComponents: [String], query: String?) -> RedditURLType {
  let subredditName = pathComponents[1]
  if pathComponents.count >= 4, pathComponents[2].lowercased() == "s" {
    if let shareURL = canonicalRedditShareURL(pathComponents: pathComponents, query: query) {
      return .shareLink(url: shareURL)
    }
    return .other
  }
  if pathComponents.count > 2, pathComponents[2].lowercased() == "comments" {
    guard pathComponents.count > 3 else { return .other }
    let postID = pathComponents[3]
    return pathComponents.count >= 6
      ? .comment(id: pathComponents[5], postID: postID, subreddit: subredditName)
      : .post(id: postID, subreddit: subredditName)
  }
  if pathComponents.count > 2, pathComponents[2].lowercased() == "wiki" {
    return .other
  }
  return .subreddit(name: subredditName)
}

package func parseRedditURL(_ rawUrlString: String) -> RedditURLType {
  let normalized = unwrapRedirectWrapperURL(rawUrlString)

  guard let urlComponents = URLComponents(string: normalized),
        let rawHost = urlComponents.host?.lowercased()
  else {
    return .other
  }

  let pathComponents = urlComponents.path.components(separatedBy: "/").filter { !$0.isEmpty }

  if rawHost == "redd.it" || rawHost == "www.redd.it" {
    if pathComponents.count == 1,
       !pathComponents[0].contains("."),
       pathComponents[0].allSatisfy({ $0.isLetter || $0.isNumber })
    {
      return .post(id: pathComponents[0], subreddit: nil)
    }
    return .other
  }

  if isRedditHost(rawHost) {
    return parseRedditHostURL(pathComponents: pathComponents, query: urlComponents.percentEncodedQuery)
  }

  if rawHost.contains("youtube.com") {
    if let videoId = urlComponents.queryItems?.first(where: { $0.name == "v" })?.value, !videoId.isEmpty {
      return .youtube(videoId: videoId)
    }
    if pathComponents.count >= 2, pathComponents[0].lowercased() == "shorts" {
      return .youtube(videoId: pathComponents[1])
    }
  } else if rawHost.contains("youtu.be"), !pathComponents.isEmpty {
    return .youtube(videoId: pathComponents[0])
  }

  return .other
}
