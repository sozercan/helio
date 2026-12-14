import Defaults
import Foundation

struct HelioTheme: Codable, Identifiable, Hashable, Defaults.Serializable {
  enum CodingKeys: String, CodingKey {
    case metadata, id, postLinks, posts, comments, lists, general
  }

  private struct Parts: Encodable, Hashable {
    var metadata: HelioThemeMeta
    var id: String
    var postLinks: SubPostsListTheme
    var posts: PostTheme
    var comments: CommentsSectionTheme
    var lists: ListsTheme
    var general: GeneralTheme
  }

  @Boxed private var parts: Parts

  var metadata: HelioThemeMeta {
    get { parts.metadata }
    set { parts.metadata = newValue }
  }

  var id: String {
    get { parts.id }
    set { parts.id = newValue }
  }

  var postLinks: SubPostsListTheme {
    get { parts.postLinks }
    set { parts.postLinks = newValue }
  }

  var posts: PostTheme {
    get { parts.posts }
    set { parts.posts = newValue }
  }

  var comments: CommentsSectionTheme {
    get { parts.comments }
    set { parts.comments = newValue }
  }

  var lists: ListsTheme {
    get { parts.lists }
    set { parts.lists = newValue }
  }

  var general: GeneralTheme {
    get { parts.general }
    set { parts.general = newValue }
  }

  init(
    metadata: HelioThemeMeta = HelioThemeMeta(),
    id: String = UUID().uuidString,
    postLinks: SubPostsListTheme,
    posts: PostTheme,
    comments: CommentsSectionTheme,
    lists: ListsTheme,
    general: GeneralTheme,
  ) {
    parts = Parts(metadata: metadata, id: id, postLinks: postLinks, posts: posts, comments: comments, lists: lists, general: general)
  }

  func encode(to encoder: Encoder) throws {
    try parts.encode(to: encoder)
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    try self.init(
      metadata: container.decode(HelioThemeMeta.self, forKey: .metadata),
      id: container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString,
      postLinks: container.decodeIfPresent(SubPostsListTheme.self, forKey: .postLinks) ?? defaultTheme.postLinks,
      posts: container.decodeIfPresent(PostTheme.self, forKey: .posts) ?? defaultTheme.posts,
      comments: container.decodeIfPresent(CommentsSectionTheme.self, forKey: .comments) ?? defaultTheme.comments,
      lists: container.decodeIfPresent(ListsTheme.self, forKey: .lists) ?? defaultTheme.lists,
      general: container.decodeIfPresent(GeneralTheme.self, forKey: .general) ?? defaultTheme.general,
    )
  }
}
