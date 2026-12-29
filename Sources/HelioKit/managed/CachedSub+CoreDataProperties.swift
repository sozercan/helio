import CoreData
import Foundation

public extension CachedSub {
  @nonobjc class func fetchRequest() -> NSFetchRequest<CachedSub> {
    NSFetchRequest<CachedSub>(entityName: "CachedSub")
  }

  @NSManaged var community_icon: String?
  @NSManaged var display_name: String?
  @NSManaged var icon_img: String?
  @NSManaged var key_color: String?
  @NSManaged var name: String?
  @NSManaged var over18: Bool
  @NSManaged var primary_color: String?
  @NSManaged var subscribers: Double
  @NSManaged var title: String?
  @NSManaged var url: String?
  @NSManaged var user_has_favorited: Bool
  @NSManaged var user_is_subscriber: Bool
  @NSManaged var uuid: String?
  @NSManaged var helioCredentialID: UUID?
  @NSManaged var multis: Set<CachedMulti>?

  internal convenience init(data: SubredditData, context: NSManagedObjectContext, credentialID: UUID) {
    self.init(context: context)
    update(data: data, credentialID: credentialID)
  }

  internal func update(data x: SubredditData, credentialID: UUID) {
    self.uuid = x.name
    self.over18 = x.over18 ?? false
    self.user_has_favorited = x.user_has_favorited ?? false
    self.user_is_subscriber = x.user_is_subscriber ?? false
    self.community_icon = x.community_icon
    self.display_name = x.display_name
    self.icon_img = x.icon_img
    self.key_color = x.key_color
    self.name = x.name
    self.primary_color = x.primary_color
    self.title = x.title
    self.url = x.url
    self.subscribers = Double(x.subscribers ?? 0)
    self.helioCredentialID = credentialID
  }
}

extension CachedSub: Identifiable {}
