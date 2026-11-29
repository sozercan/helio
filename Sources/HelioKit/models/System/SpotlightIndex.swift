import CoreSpotlight
import Defaults
import Foundation
import os

extension Defaults.Keys {
  static let indexSubredditsInSpotlight = Key<Bool>("indexSubredditsInSpotlight", default: false)
}

enum SpotlightIndex {
  static let domain = "com.sertacozercan.helio.subreddits"
  static let prefix = "subreddit:"
  private static let logger = Logger(subsystem: "com.sertacozercan.helio", category: "Spotlight")

  static func identifier(for subreddit: String) -> String {
    prefix + subreddit.lowercased()
  }

  static func subreddit(from identifier: String) -> String? {
    guard identifier.hasPrefix(prefix) else { return nil }
    let name = String(identifier.dropFirst(prefix.count))
    return name.isEmpty ? nil : name
  }

  static func items(for subreddits: [String]) -> [CSSearchableItem] {
    Set(subreddits.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }).sorted().map { name in
      let attributes = CSSearchableItemAttributeSet(contentType: .content)
      attributes.title = "r/\(name)"
      attributes.keywords = [name, "reddit"]
      return CSSearchableItem(uniqueIdentifier: identifier(for: name), domainIdentifier: domain, attributeSet: attributes)
    }
  }

  static func replace(with subreddits: [String]) async {
    let index = CSSearchableIndex.default()
    do {
      try await index.deleteSearchableItems(withDomainIdentifiers: [domain])
      guard Defaults[.indexSubredditsInSpotlight] else { return }
      try await index.indexSearchableItems(items(for: subreddits))
    } catch {
      logger.error("Spotlight indexing failed: \(error.localizedDescription)")
    }
  }

  static func clear() async {
    try? await CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domain])
  }
}
