import CoreData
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

  static func apply(_ subreddits: [String]?) async {
    let index = CSSearchableIndex.default()
    do {
      try await index.deleteSearchableItems(withDomainIdentifiers: [domain])
      guard let subreddits, Defaults[.indexSubredditsInSpotlight], !Task.isCancelled else { return }
      try await index.indexSearchableItems(items(for: subreddits))
    } catch {
      logger.error("Spotlight indexing failed: \(error.localizedDescription)")
    }
  }
}

@MainActor
final class SpotlightSync {
  static let shared = SpotlightSync()

  private var generation = 0
  private var tail: Task<Void, Never>?
  private var saveObserver: NSObjectProtocol?
  private var pendingRefresh: Task<Void, Never>?

  nonisolated static func touchesSubscriptions(_ note: Notification) -> Bool {
    let keys = [NSInsertedObjectsKey, NSUpdatedObjectsKey, NSDeletedObjectsKey]
    return keys.contains { key in
      (note.userInfo?[key] as? Set<NSManagedObject>)?.contains { $0 is CachedSub } ?? false
    }
  }

  func observeSubscriptionChanges() {
    guard saveObserver == nil else { return }
    saveObserver = NotificationCenter.default.addObserver(forName: .NSManagedObjectContextDidSave, object: nil, queue: nil) { note in
      guard Defaults[.indexSubredditsInSpotlight], Self.touchesSubscriptions(note) else { return }
      Task { @MainActor in
        SpotlightSync.shared.scheduleRefresh()
      }
    }
  }

  func scheduleRefresh() {
    pendingRefresh?.cancel()
    pendingRefresh = Task { @MainActor [weak self] in
      try? await Task.sleep(for: .seconds(1))
      guard let self, !Task.isCancelled else { return }
      self.refreshFromStore()
    }
  }

  func update(_ subreddits: [String]?) {
    generation += 1
    let current = generation
    let previous = tail
    tail = Task { @MainActor [weak self] in
      await previous?.value
      guard let self, current == self.generation else { return }
      await SpotlightIndex.apply(Defaults[.indexSubredditsInSpotlight] ? subreddits : nil)
    }
  }

  func refreshFromStore(manager: RedditCredentialsManager = .shared, context: NSManagedObjectContext = PersistenceController.shared.container.viewContext) {
    guard Defaults[.indexSubredditsInSpotlight], let credential = manager.selectedCredential, credential.validationStatus == .authorized else {
      update(nil)
      return
    }
    let request = CachedSub.fetchRequest()
    request.predicate = NSPredicate(format: "helioCredentialID == %@ AND user_is_subscriber == YES", credential.id as CVarArg)
    let names = ((try? context.fetch(request)) ?? []).compactMap(\.display_name)
    update(names)
  }
}
