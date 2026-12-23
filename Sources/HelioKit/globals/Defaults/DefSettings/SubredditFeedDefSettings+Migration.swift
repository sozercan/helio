import CoreData
import Defaults
import Foundation

extension SubredditFeedDefSettings {
  static let canvasKey = "canvasSubreddits"

  static func migrateStored(in defaults: UserDefaults = .standard, names: () -> [String: SubredditName] = { CachedSub.namesByFullname() }) {
    let key = Defaults.Key<SubredditFeedDefSettings>(Defaults.Keys.SubredditFeedDefSettings.name, default: .init(), suite: defaults)
    let canvas = defaults.stringArray(forKey: canvasKey)
    guard canvas != nil || defaults.string(forKey: key.name)?.contains("\"\(OldKeys.compactPerSubreddit.rawValue)\"") == true else { return }
    var settings = Defaults[key]
    settings.layouts.merge(PerFeed(stored: Dictionary((canvas ?? []).map { ($0, .canvas) }, uniquingKeysWith: { $1 }), keepsBuiltInFeeds: true))
    if settings.hasSubredditIDs {
      settings.replaceSubredditIDs(names(), overwriting: true)
    }
    Defaults[key] = settings
    defaults.removeObject(forKey: canvasKey)
  }

  static func learnSubredditNames(_ names: @autoclosure () -> [String: SubredditName]) {
    guard CachedDefaults[.SubredditFeedDefSettings].hasSubredditIDs else { return }
    let names = names()
    Task { @MainActor in
      var settings = Defaults[.SubredditFeedDefSettings]
      settings.replaceSubredditIDs(names, overwriting: false)
      if settings != Defaults[.SubredditFeedDefSettings] {
        Defaults[.SubredditFeedDefSettings] = settings
      }
    }
  }
}

extension CachedSub {
  static func namesByFullname(in context: NSManagedObjectContext = PersistenceController.shared.container.viewContext) -> [String: SubredditName] {
    context.performAndWait {
      let subs = (try? context.fetch(CachedSub.fetchRequest())) ?? []
      return Dictionary(subs.compactMap { sub in
        guard let id = sub.uuid, let name = sub.display_name.flatMap({ SubredditName($0) }) else { return nil }
        return (id, name)
      }, uniquingKeysWith: { $1 })
    }
  }
}
