import CoreData
import CoreSpotlight
import Testing
@testable import HelioKit

struct SystemIntegrationTests {
  @Test func roundTripsSpotlightIdentifiers() {
    let id = SpotlightIndex.identifier(for: "Swift")
    #expect(id == "subreddit:swift")
    #expect(SpotlightIndex.subreddit(from: id) == "swift")
    #expect(SpotlightIndex.subreddit(from: "post:abc") == nil)
    #expect(SpotlightIndex.subreddit(from: "subreddit:") == nil)
  }

  @Test func indexesEachSubredditOnce() {
    let items = SpotlightIndex.items(for: ["swift", "swift", " ", "apple"])
    #expect(items.map(\.uniqueIdentifier) == ["subreddit:apple", "subreddit:swift"])
    #expect(items.first?.attributeSet.title == "r/apple")
    #expect(items.allSatisfy { $0.domainIdentifier == SpotlightIndex.domain })
  }

  @Test func opensSubredditsNamedLikeBuiltInFeedsAsSubreddits() {
    #expect(Subreddit(name: "home").feed == .subreddit("home"))
    #expect(Subreddit(name: "home").id != Subreddit(.home).id)
    #expect(Subreddit(name: "All").feed == .all)
  }

  @MainActor
  @Test func notesSavesThatTouchSubscriptions() {
    let entity = NSEntityDescription()
    entity.name = "CachedSub"
    entity.managedObjectClassName = NSStringFromClass(CachedSub.self)
    let sub = CachedSub(entity: entity, insertInto: nil)
    let touching = Notification(name: .NSManagedObjectContextDidSave, userInfo: [NSInsertedObjectsKey: Set<NSManagedObject>([sub])])
    let other = Notification(name: .NSManagedObjectContextDidSave, userInfo: [NSInsertedObjectsKey: Set<NSManagedObject>()])
    #expect(SpotlightSync.touchesSubscriptions(touching))
    #expect(!SpotlightSync.touchesSubscriptions(other))
  }
}
