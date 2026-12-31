import CoreData
import Testing
@testable import HelioKit

extension SubredditName: ExpressibleByStringLiteral {
  public init(stringLiteral value: String) {
    self = SubredditName(value)!
  }
}

@MainActor
struct SubredditNameTests {
  @Test func flairsCachedBeforeTheDetailsLoadAreStillFoundAfterwards() throws {
    let context = try filterContext()
    CachedFilter.store([flair("News"), flair("Help")], for: "swift", in: context)
    let request = CachedFilter.fetchRequest()
    request.predicate = CachedFilter.predicate(for: SubredditName("Swift"))
    #expect(try Set(context.fetch(request).map(\.text)) == ["News", "Help"])
  }

  @Test func flairsCachedTwiceUnderDifferentCapitalsBecomeOne() throws {
    let context = try filterContext()
    for subID in ["swift", "Swift"] {
      let old = CachedFilter(context: context)
      old.subID = subID
      old.text = "News"
      old.type = .flair
    }
    try context.save()
    CachedFilter.store([flair("News")], for: "Swift", in: context)
    #expect(try context.fetch(CachedFilter.fetchRequest()).map(\.subID) == ["swift"])
  }

  @Test func flairsSeenOnPostsCanBePicked() throws {
    let context = try filterContext()
    var post = PostData.fixture(id: "a", subreddit: "swift")
    post.link_flair_text = "News"
    CachedFilter.storeFlairs(of: [post, post], for: "Swift", in: context)
    let saved = try context.fetch(CachedFilter.fetchRequest())
    #expect(saved.map(\.text) == ["News"])
    #expect(saved.map(\.type) == [.flair])
    saved.first?.setValue("modFlair", forKey: "rawType")
    #expect(saved.first?.getShallow().type == .flair)
  }

  private func flair(_ text: String) -> Flair {
    Flair(text: text, text_color: nil, mod_only: nil, background_color: nil, id: text)
  }

  private func filterContext() throws -> NSManagedObjectContext {
    let entity = NSEntityDescription()
    entity.name = "CachedFilter"
    entity.managedObjectClassName = NSStringFromClass(CachedFilter.self)
    entity.properties = ["bgColor", "subID", "text", "textColor", "rawType"].map { name in
      let attribute = NSAttributeDescription()
      attribute.name = name
      attribute.attributeType = .stringAttributeType
      attribute.isOptional = true
      return attribute
    }
    let model = NSManagedObjectModel()
    model.entities = [entity]
    let container = NSPersistentContainer(name: "Test", managedObjectModel: model)
    try container.persistentStoreCoordinator.addPersistentStore(ofType: NSSQLiteStoreType, configurationName: nil, at: URL(fileURLWithPath: "/dev/null"))
    return container.viewContext
  }
}
