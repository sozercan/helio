import CoreData
import Foundation

@MainActor
func cleanCredentialOrphanEntities() {
  guard !RedditCredentialsManager.shared.savedAccountsAreUnreadable else { return }
  let credentialIDs = RedditCredentialsManager.shared.credentials.map(\.id)
  func clean(_ e: String) {
    let context = PersistenceController.shared.container.viewContext
    let predicates = credentialIDs.map { NSPredicate(format: "helioCredentialID != %@", $0 as CVarArg) }
    let fetchRequest: NSFetchRequest<NSFetchRequestResult> = NSFetchRequest(entityName: e)
    fetchRequest.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
    let deleteRequest = NSBatchDeleteRequest(fetchRequest: fetchRequest)
    do {
      _ = try context.performAndWait { try context.executeAndMergeChanges(deleteRequest) }
    } catch _ as NSError {}
  }
  PersistenceController.shared.container.viewContext.performAndWait {
    clean("CachedSub")
    clean("CachedMulti")
  }
}
