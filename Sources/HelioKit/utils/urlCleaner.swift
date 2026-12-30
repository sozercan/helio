import Foundation

func cleanURL(url: URL, showPath: Bool = true) -> String {
  var newURL = ""

  if let host = url.host {
    newURL = host.lowercased().hasPrefix("www.") ? String(host.dropFirst("www.".count)) : host
  }

  if showPath {
    if !url.path.isEmpty {
      newURL += url.path()
    }
  }

  if newURL.isEmpty {
    newURL = "Invalid URL"
  }

  return newURL
}
