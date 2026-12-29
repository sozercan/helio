import Defaults
import Foundation

struct SubredditData: Codable, GenericRedditEntityDataType, Defaults.Serializable, Identifiable, Sendable {
  var display_name: String? = nil
  var title: String? = nil
  var primary_color: String? = nil
  var icon_img: String? = nil
  var accounts_active: Int? = nil
  var subscribers: Int? = nil
  var name: String
  var public_description: RedditMarkdown
  var user_has_favorited: Bool? = nil
  var community_icon: String? = nil
  var over18: Bool? = nil
  var key_color: String? = nil
  var created: Double? = nil
  var user_is_subscriber: Bool? = nil
  var id: String
  var description: RedditMarkdown? = nil
  var url: String
  let subreddit_type: String?

  var subredditIconKit: SubredditIconKit {
    let communityIconArr = community_icon?.split(separator: "?") ?? []
    let iconRaw = icon_img == "" || icon_img == nil ? !communityIconArr.isEmpty ? String(communityIconArr[0]) : "" : icon_img
    let name = display_name ?? ""
    let iconURLStr = iconRaw == "" ? nil : iconRaw
    let color = firstNonEmptyString(key_color, primary_color, "#828282") ?? ""

    return SubredditIconKit(url: iconURLStr, initialLetter: String(name.prefix(1)).uppercased(), color: String((firstNonEmptyString(color, "#828282") ?? "").dropFirst(1)))
  }

  var identity: Feed {
    Feed(named: [display_name, url].compactMap(\.self).lazy.compactMap { SubredditName($0) }.first ?? SubredditName(verbatim: name))
  }

  func takingAccountState(from cached: SubredditData) -> SubredditData {
    var data = self
    data.user_has_favorited = cached.user_has_favorited ?? data.user_has_favorited
    data.user_is_subscriber = cached.user_is_subscriber ?? data.user_is_subscriber
    return data
  }

  enum CodingKeys: String, CodingKey {
    case display_name, title, primary_color, icon_img, accounts_active, subscribers, name, public_description, user_has_favorited, community_icon, over18, key_color, created, user_is_subscriber, id, description, url, subreddit_type
  }

  init(entity: CachedSub) {
    self.public_description = ""
    self.subreddit_type = "public"

    let x = entity
    self.over18 = x.over18
    self.user_has_favorited = x.user_has_favorited
    self.user_is_subscriber = x.user_is_subscriber
    self.community_icon = x.community_icon
    self.display_name = x.display_name
    self.icon_img = x.icon_img
    self.key_color = x.key_color
    self.name = x.name ?? ""
    self.primary_color = x.primary_color
    self.title = x.title
    self.url = x.url ?? ""
    self.id = x.uuid.map { ThingID(fullname: $0)?.bareID ?? $0 } ?? UUID().uuidString
    self.subscribers = Int(x.subscribers)
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)

    let id: String
    if let idValue = try? container.decode(String.self, forKey: .id) {
      id = idValue
    } else if let nameValue = try? container.decode(String.self, forKey: .name) {
      id = nameValue
    } else {
      throw DecodingError.dataCorrupted(
        .init(codingPath: decoder.codingPath,
              debugDescription: "Unable to decode identification."),
      )
    }

    self.id = id

    self.subreddit_type = try container.decodeIfPresent(String.self, forKey: .subreddit_type)
    self.display_name = try container.decodeIfPresent(String.self, forKey: .display_name)
    self.title = try container.decodeIfPresent(String.self, forKey: .title)
    self.primary_color = try container.decodeIfPresent(String.self, forKey: .primary_color)
    self.icon_img = try container.decodeIfPresent(String.self, forKey: .icon_img)
    self.accounts_active = try container.decodeIfPresent(Int.self, forKey: .accounts_active)
    self.subscribers = try container.decodeIfPresent(Int.self, forKey: .subscribers)
    self.name = try container.decode(String.self, forKey: .name)
    self.public_description = try container.decode(RedditMarkdown.self, forKey: .public_description)
    self.user_has_favorited = try container.decodeIfPresent(Bool.self, forKey: .user_has_favorited)
    self.community_icon = try container.decodeIfPresent(String.self, forKey: .community_icon)
    self.key_color = try container.decodeIfPresent(String.self, forKey: .key_color)
    self.created = try container.decodeIfPresent(Double.self, forKey: .created)
    self.user_is_subscriber = try container.decodeIfPresent(Bool.self, forKey: .user_is_subscriber)
    self.description = try container.decodeIfPresent(RedditMarkdown.self, forKey: .description)
    self.url = try container.decode(String.self, forKey: .url)
    self.over18 = try container.decodeIfPresent(Bool.self, forKey: .over18)
  }
}
