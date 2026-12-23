import CoreData

struct CollapsedCommentStore {
  var context: () -> NSManagedObjectContext = { PersistenceController.shared.primaryBGContext }

  func load(_ ids: [String]) -> [String: Bool] {
    guard let context = context().ifKnows("CollapsedComment"), !ids.isEmpty else { return [:] }
    let request = CollapsedComment.fetchRequest()
    request.predicate = NSPredicate(format: "commentID IN %@", ids)
    return context.performAndWait {
      Dictionary(((try? context.fetch(request)) ?? []).compactMap { row in row.commentID.map { ($0, !row.expanded) } }, uniquingKeysWith: { first, _ in first })
    }
  }

  func save(_ id: String, collapsed: Bool?) {
    guard let context = context().ifKnows("CollapsedComment") else { return }
    context.perform {
      let request = CollapsedComment.fetchRequest()
      request.predicate = NSPredicate(format: "commentID == %@", id)
      do {
        let rows = try context.fetch(request)
        if let collapsed {
          let row = rows.first ?? NSEntityDescription.insertNewObject(forEntityName: "CollapsedComment", into: context) as? CollapsedComment
          row?.commentID = id
          row?.expanded = !collapsed
        } else {
          rows.forEach(context.delete)
        }
        try context.save()
      } catch {
        context.rollback()
      }
    }
  }
}

extension NSManagedObjectContext {
  func ifKnows(_ entity: String) -> NSManagedObjectContext? {
    persistentStoreCoordinator?.managedObjectModel.entitiesByName[entity] == nil ? nil : self
  }
}
