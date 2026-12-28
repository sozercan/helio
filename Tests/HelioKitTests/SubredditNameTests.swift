import CoreData
import Testing
@testable import HelioKit

extension SubredditName: @retroactive ExpressibleByStringLiteral {
  public init(stringLiteral value: String) {
    self = SubredditName(value)!
  }
}

@MainActor
struct SubredditNameTests {
  @Test(arguments: ["Swift", "swift", "r/swift", "R/Swift", "/r/swift/", " swift ", "/r/swift/new", "https://www.reddit.com/r/swift/?sort=new"])
  func everySpellingNamesTheSameSubreddit(raw: String) {
    #expect(SubredditName(raw) == SubredditName("swift"))
    #expect(SubredditName(raw)?.key == "swift")
  }

  @Test(arguments: ["", " ", "/", "r/", "/r/", "https://www.reddit.com/r/?sort=new"])
  func nothingIsNotAName(raw: String) {
    #expect(SubredditName(raw) == nil)
  }

  @Test(arguments: [
    ("Example_Sub42", "Example_Sub42"),
    ("/r/ExampleSub/", "ExampleSub"),
    (" \tExample_Sub42\n", "Example_Sub42"),
    ("CAFÉ_東京", "CAFÉ_東京"),
    ("Example_Sub42?sort=new", "Example_Sub42"),
    ("Example_Sub42#top", "Example_Sub42"),
    ("https://www.reddit.com/R/Example_Sub42/comments/abc?sort=new#top", "Example_Sub42"),
  ])
  func preservesSpellingAndLowercasesTheKey(raw: String, expected: String) {
    let subreddit = SubredditName(raw)
    #expect(subreddit?.name == expected)
    #expect(subreddit?.key == expected.lowercased())
  }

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
    Flair(type: "text", text_editable: nil, allowable_content: nil, text: text, max_emojis: nil, text_color: nil, mod_only: nil, css_class: nil, background_color: nil, id: text)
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
