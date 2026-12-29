import Foundation

func rootURL(_ str: String) -> URL? {
  if let url = URL(string: str) {
    var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    components?.query = nil
    return components?.url
  }
  return nil
}
