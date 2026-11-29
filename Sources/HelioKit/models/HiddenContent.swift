import Foundation

@MainActor
@Observable
final class HiddenContent {
  static let shared = HiddenContent()

  private(set) var postIDs: Set<String> = []
  private(set) var authors: Set<String> = []

  func isHidden(_ fullname: String) -> Bool {
    postIDs.contains(fullname)
  }

  func setHidden(_ hidden: Bool, fullname: String) {
    if hidden {
      postIDs.insert(fullname)
    } else {
      postIDs.remove(fullname)
    }
  }

  func blocked(_ author: String) {
    authors.insert(author.lowercased())
  }

  var snapshot: (postIDs: Set<String>, authors: Set<String>) {
    (postIDs, authors)
  }
}

@MainActor
extension Post {
  var isHiddenByUser: Bool {
    guard let data else { return false }
    return HiddenContent.shared.isHidden(data.name) || data.hidden
  }

  func toggleHidden() async -> Bool {
    guard let fullname = data?.name else { return false }
    let hide = !isHiddenByUser
    HiddenContent.shared.setHidden(hide, fullname: fullname)
    let succeeded = await RedditAPI.shared.setHidden(hide, fullname: fullname)
    if !succeeded {
      HiddenContent.shared.setHidden(!hide, fullname: fullname)
    }
    return succeeded
  }
}
