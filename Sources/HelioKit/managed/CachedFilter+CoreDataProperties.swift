import CoreData
import Foundation

struct ShallowCachedFilter: Equatable, Hashable {
  private(set) var text: String
  private(set) var rawType: String
  var type: CachedFilter.FilterType {
    CachedFilter.FilterType(rawValue: self.rawType) ?? .flair
  }
}

extension CachedFilter {
  @nonobjc public class func fetchRequest() -> NSFetchRequest<CachedFilter> {
    NSFetchRequest<CachedFilter>(entityName: "CachedFilter")
  }

  static func predicate(for subreddit: SubredditName?) -> NSPredicate {
    subreddit.map { NSPredicate(format: "subID ==[c] %@", $0.key) } ?? NSPredicate(value: false)
  }

  @NSManaged public var subID: String
  @NSManaged public var text: String
  @NSManaged fileprivate var rawType: String

  static func store(_ flairs: [Flair], for subreddit: SubredditName, in context: NSManagedObjectContext) {
    let request = fetchRequest()
    request.predicate = predicate(for: subreddit)
    var existing: [String: CachedFilter] = [:]
    for filter in (try? context.fetch(request)) ?? [] {
      if existing[filter.text] == nil {
        existing[filter.text] = filter
      } else {
        context.delete(filter)
      }
    }
    for flair in flairs {
      let filter = existing[flair.text] ?? CachedFilter(context: context)
      existing[flair.text] = filter
      filter.update(flair, subID: subreddit.key)
    }
    try? context.save()
  }

  static func storeFlairs(of posts: [PostData], for subreddit: SubredditName, in context: NSManagedObjectContext) {
    let request = fetchRequest()
    request.predicate = predicate(for: subreddit)
    var known = Set(((try? context.fetch(request)) ?? []).map(\.text))
    for post in posts {
      guard let text = post.link_flair_text, known.insert(text).inserted else { continue }
      let filter = CachedFilter(context: context)
      filter.subID = subreddit.key
      filter.type = .flair
      filter.text = text
    }
    if context.hasChanges {
      try? context.save()
    }
  }

  func getShallow() -> ShallowCachedFilter {
    ShallowCachedFilter(text: text, rawType: rawType)
  }

  var type: FilterType {
    get { self.managedObjectContext?.performAndWait {
      FilterType(rawValue: self.rawType) ?? .flair
    } ?? .flair }
    set { self.managedObjectContext?.performAndWait { self.rawType = newValue.rawValue } }
  }

  enum FilterType: String {
    case flair, modOnly
  }

  func update(_ flair: Flair, subID: String? = nil) {
    self.text = flair.text
    if let subID {
      self.subID = subID
    }
    self.type = (flair.mod_only ?? false) ? .modOnly : .flair
  }
}
