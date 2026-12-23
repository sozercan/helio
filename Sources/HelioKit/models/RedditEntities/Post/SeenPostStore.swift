import CoreData
import Foundation

struct SeenPostStore {
  var context: () -> NSManagedObjectContext = { PersistenceController.shared.primaryBGContext }

  func load(_ ids: [String]) -> [String: ReadMark] {
    guard let context = usableContext, !ids.isEmpty else { return [:] }
    let request = NSFetchRequest<NSDictionary>(entityName: "SeenPost")
    request.predicate = NSPredicate(format: "postID IN %@", ids)
    request.resultType = .dictionaryResultType
    request.propertiesToFetch = ["postID", "numComments", "seenComments"]
    let rows = context.performAndWait { (try? context.fetch(request)) ?? [] }
    return Dictionary(rows.compactMap { row in
      (row["postID"] as? String).map { ($0, ReadMark(commentCount: row["numComments"] as? Int ?? 0, commentIDs: row["seenComments"] as? String)) }
    }, uniquingKeysWith: { first, _ in first })
  }

  func save(_ id: String, _ mark: @escaping () -> ReadMark??) {
    guard let context = usableContext else { return }
    context.perform {
      guard let mark = mark() else { return }
      let request = SeenPost.fetchRequest()
      request.predicate = NSPredicate(format: "postID == %@", id)
      do {
        let rows = try context.fetch(request)
        if let mark {
          let row = rows.first ?? NSEntityDescription.insertNewObject(forEntityName: "SeenPost", into: context) as? SeenPost
          row?.postID = id
          row?.numComments = Int32(clamping: mark.commentCount)
          row?.seenComments = mark.commentIDs
        } else {
          rows.forEach(context.delete)
        }
        try context.save()
      } catch {
        context.rollback()
      }
    }
  }

  private var usableContext: NSManagedObjectContext? {
    let context = context()
    return context.persistentStoreCoordinator?.managedObjectModel.entitiesByName["SeenPost"] == nil ? nil : context
  }
}
