import Foundation

struct PostData: GenericRedditEntityDataType {
  let subreddit: String
  var selftext: RedditMarkdown?
  var author_fullname: String?
  var saved: Bool
  let title: String
  let subreddit_name_prefixed: String
  let hidden: Bool
  var ups: Int
  let hide_score: Bool
  var post_hint: String?
  let name: String
  var link_flair_text_color: String?
  let upvote_ratio: Double
  let is_self: Bool
  let created: Double
  let domain: String
  let id: String
  let author: String
  let num_comments: Int
  let permalink: String
  let url: String
  var is_gallery: Bool?
  var gallery_data: GalleryData?
  var crosspost_parent_list: [PostData]?
  var media_metadata: [String: MediaMetadataItem?]?
  var link_flair_text: String?
  var thumbnail: String?
  var author_flair_text: String?
  var author_flair_richtext: [FlairRichtext]?
  var media: Media?
  var approved_by: String?
  var removed_by_category: String?
  var likes: Bool?
  var stickied: Bool?
  var archived: Bool?
  var over_18: Bool?
  var spoiler: Bool?
  var locked: Bool?
  var can_mod_post: Bool?
  var distinguished: String?
  var subreddit_id: String?
  var link_flair_background_color: String?
  var preview: Preview?
  var poll_data: PollData?
  var suggested_sort: String?

  var suggestedSort: CommentSortOption? {
    suggested_sort.flatMap { suggested in CommentSortOption.allCases.first { $0.rawVal.value == suggested.lowercased() } }
  }

  var identity: ThingID {
    ThingID(.post, id)
  }

  var authorFlair: FlairLabel? {
    FlairLabel(author_flair_text, richtext: author_flair_richtext)
  }

  var linkFlair: FlairLabel? {
    FlairLabel(link_flair_text)
  }

  var badgeKit: BadgeKit {
    BadgeKit(
      numComments: num_comments,
      saved: saved,
      author: Author(author),
      userFlair: authorFlair,
      created: created,
    )
  }

  var displayedScore: Score {
    Score(ups, isHidden: hide_score)
  }

  var votesKit: VotesKit {
    VotesKit(score: displayedScore, ratio: upvote_ratio, likes: likes, id: id)
  }

  var acceptsReplies: Bool {
    !(archived ?? false) && (!(locked ?? false) || (can_mod_post ?? false))
  }

  static func fixture(
    id: String,
    subreddit: String = "Apple",
    title: String = "Helio won as the best app in the universe",
    author: String = "Helio",
    domain: String = "",
    url: String = "https://raw.githubusercontent.com/sozercan/helio/main/App/Helio/Assets.xcassets/appIcons/iconStandard.appiconset/iconStandard.png",
  ) -> PostData {
    PostData(
      subreddit: subreddit,
      selftext: "Helio is simply the best app to ever exist. Other apps bow down before it's greatness.",
      author_fullname: SAMPLE_USER_AVATAR,
      saved: false,
      title: title,
      subreddit_name_prefixed: "r/\(subreddit)",
      hidden: false,
      ups: 453,
      hide_score: false,
      name: ThingID(.post, id).fullname,
      upvote_ratio: 1.0,
      is_self: false,
      created: Date().timeIntervalSince1970 - 115_200,
      domain: domain,
      id: id,
      author: author,
      num_comments: 42,
      permalink: "",
      url: url,
      link_flair_text: "⭐ Amazing News",
    )
  }
}

extension PostData: MarkableData {
  var voteTotal: Int {
    get { ups }
    set { ups = newValue }
  }

  var isSaved: Bool {
    get { saved }
    set { saved = newValue }
  }
}

struct GalleryData: Codable, Hashable {
  let items: [GalleryDataItem]?
}

struct GalleryDataItem: Codable, Hashable {
  let media_id: String
}

struct MediaMetadataItem: Codable, Hashable {
  let status: String
  let e: String?
  let m: String?
  let p: [MediaMetadataItemSize]?
  let s: MediaMetadataItemSize?
}

struct MediaMetadataItemSize: Codable, Hashable {
  let x: Int
  let y: Int
  let u: String?
  let gif: String?
  let mp4: String?

  init(x: Int, y: Int, u: String? = nil, gif: String? = nil, mp4: String? = nil) {
    self.x = x
    self.y = y
    self.u = u
    self.gif = gif
    self.mp4 = mp4
  }
}

struct PreviewImg: Codable, Hashable {
  let url: String?
  let width: Int?
  let height: Int?
  let id: String?
}

struct PreviewImgCollection: Codable, Hashable {
  let source: PreviewImg?
  let resolutions: [PreviewImg]?
  var variants: PreviewVariants?
}

struct PreviewVariants: Codable, Hashable {
  let mp4: PreviewVariant?
}

struct PreviewVariant: Codable, Hashable {
  let source: PreviewImg?
  let resolutions: [PreviewImg]?
}

struct RedditVideoPreview: Codable, Hashable {
  let fallback_url: String?
  let height: Double?
  let width: Double?
  let dash_url: String?
  let hls_url: String?
}

struct Preview: Codable, Hashable {
  let images: [PreviewImgCollection]?
  let reddit_video_preview: RedditVideoPreview?
}

struct Media: Codable, Hashable {
  let type: String?
  let oembed: Oembed?
  let reddit_video: RedditVideo?
}

struct Oembed: Codable, Hashable {
  let height: Int?
  let width: Int?
  let html: String?
  let thumbnail_url: String?
}

struct RedditVideo: Codable, Hashable {
  let fallback_url: String?
  let height: Int?
  let width: Int?
  let dash_url: String?
  let hls_url: String?
}
