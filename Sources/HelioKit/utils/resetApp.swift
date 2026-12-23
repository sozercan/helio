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
  let entities = container.managedObjectModel.entities
  let usesSQLite = container.persistentStoreCoordinator.persistentStores.allSatisfy { $0.type == NSSQLiteStoreType }
  for entity in entities where names?.contains(entity.name ?? "") ?? true {
    if let name = entity.name {
      delete(entityName: name)
    }
  }

  func delete(entityName: String) {
    let fetchRequest = NSFetchRequest<NSFetchRequestResult>(entityName: entityName)
    if usesSQLite {
      let deleteRequest = NSBatchDeleteRequest(fetchRequest: fetchRequest)
      do {
        _ = try container.viewContext.performAndWait {
          try container.viewContext.executeAndMergeChanges(deleteRequest)
        }
      } catch let error as NSError {
        debugPrint(error)
      }
    } else {
      container.viewContext.performAndWait {
        do {
          if let objects = try container.viewContext.fetch(fetchRequest) as? [NSManagedObject] {
            for object in objects {
              container.viewContext.delete(object)
            }
            if container.viewContext.hasChanges {
              try container.viewContext.save()
            }
          }
        } catch let error as NSError {
          debugPrint(error)
        }
      }
    }
  }
}

@MainActor
func clearReadHistory() {
  ThingMarks.shared.forgetReads()
  resetCoreData(deleting: ["SeenPost"])
  RecentlyReadStore.shared.clearAll()
}
