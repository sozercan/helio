import CoreData
import Defaults
import Foundation
import KeychainAccess

extension Defaults.Keys {
  static let resettablePreferences: [Defaults._AnyKey] = [
    .PostLinkDefSettings, .VideoDefSettings, .AppearanceDefSettings, .BehaviorDefSettings,
    .SubredditFeedDefSettings, .CommentLinkDefSettings, .CommentsSectionDefSettings,
    .PostPageDefSettings, .darkBackground, .ContentFilterDefSettings, .contentTextSizeAdjustment,
  ]
}

func resetPreferences() {
  Defaults.reset(Defaults.Keys.resettablePreferences)
  Defaults[.ThemesDefSettings].selection = ThemesDefSettings().selection
}

func resetCaches() {
  Caches.streamable.removeAll()
}

func clearCachedEntities(container: NSPersistentContainer = PersistenceController.shared.container) {
  resetCoreData(deleting: ["CachedFilter", "CachedMulti", "CachedSub"], container: container)
}

func resetCoreData(deleting names: Set<String>? = nil, container: NSPersistentContainer = PersistenceController.shared.container) {
  for entity in container.managedObjectModel.entities where names?.contains(entity.name ?? "") ?? true {
    if let name = entity.name {
      deleteEntities(named: name, container: container)
    }
  }
}

func deleteEntities(named name: String, matching predicate: NSPredicate? = nil, container: NSPersistentContainer = PersistenceController.shared.container) {
  let context = container.viewContext
  let fetchRequest = NSFetchRequest<NSFetchRequestResult>(entityName: name)
  fetchRequest.predicate = predicate
  let supportsBatchDelete = container.persistentStoreCoordinator.persistentStores.allSatisfy { $0.type == NSSQLiteStoreType }
  context.performAndWait {
    do {
      if supportsBatchDelete {
        try context.executeAndMergeChanges(NSBatchDeleteRequest(fetchRequest: fetchRequest))
      } else if let objects = try context.fetch(fetchRequest) as? [NSManagedObject] {
        for object in objects {
          context.delete(object)
        }
        if context.hasChanges {
          try context.save()
        }
      }
    } catch let error as NSError {
      debugPrint(error)
    }
  }
}

@MainActor
func clearReadHistory() {
  ThingMarks.shared.forgetReads()
  resetCoreData(deleting: ["SeenPost"])
  RecentlyReadStore.shared.clearAll()
}
