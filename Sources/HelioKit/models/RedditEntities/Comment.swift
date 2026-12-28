import Defaults
import Foundation
import NukeUI
import SwiftUI

typealias Comment = GenericRedditEntity<CommentData, CommentHelioData>

extension Comment {
  convenience init(data: CommentData, account: RedditCredential.AuthorizationID?) {
    self.init(identity: data.identity, data: ThingMarks.shared.reconciled(data, for: account))
    setupHelioData()
    ThingMarks.shared.join(self, for: account)
  }

  func fetchItself() {
    let identity = identity
    Task(priority: .utility) {
      if let account = await ScreenAccount.selected?.credential, let data = await RedditInfoLoader.shared.comment(identity, account: account) {
        await MainActor.run {
          withAnimation {
            self.data = ThingMarks.shared.reconciled(data, for: account.authorizationID)
            ThingMarks.shared.join(self, for: account.authorizationID)
            if self.helioData == nil {
              self.setupHelioData()
            }
          }
        }
      }
    }
  }

  func setupHelioData() {
    let isAutoModeratorNotice = data?.depth == 0 && data?.author == "AutoModerator"
    helioData = CommentHelioData(startsCollapsed: data?.collapsed == true || (isAutoModeratorNotice && CachedDefaults[.CommentsSectionDefSettings].collapseAutoModerator))
  }

  @MainActor
  var isCollapsed: Bool {
    isCollapsed(blockedAuthors: nil)
  }

  @MainActor
  func isCollapsed(blockedAuthors: Set<String>?) -> Bool {
    helioData?.userCollapse ?? collapsesByDefault(blockedAuthors: blockedAuthors)
  }

  @MainActor
  private func collapsesByDefault(blockedAuthors: Set<String>?) -> Bool {
    helioData?.startsCollapsed == true || HiddenContent.shared.isBlocked(data?.author, in: blockedAuthors)
  }

  @MainActor
  func toggleCollapsed(store: CollapsedCommentStore = .init()) {
    let collapsed = !isCollapsed
    helioData?.userCollapse = collapsed
    store.save(id, collapsed: collapsed == collapsesByDefault(blockedAuthors: nil) ? nil : collapsed)
  }

  func reply(_ text: String, account: RedditCredential) async -> RedditAPI.CommentWriteResult {
    let result = await RedditAPI.shared.newReply(text, fullname, account: account)
    if case let .submitted(sent) = result {
      let reply = sent.filled(author: account.user, depth: (data?.depth ?? 0) + 1, link: data?.link_id, subreddit: data?.subreddit)
      await MainActor.run {
        withAnimation {
          helioData?.thread?.insert(Comment(data: reply, account: account.authorizationID), under: identity)
        }
      }
    }
    return result
  }

  func edit(_ newBody: String, account: RedditCredential) async -> RedditAPI.CommentWriteResult {
    let result = await RedditAPI.shared.edit(fullname: fullname, newText: newBody, account: account)
    if case let .submitted(serverComment) = result {
      await MainActor.run {
        withAnimation {
          self.data?.body = serverComment.body
        }
      }
    }
    return result
  }

  func del(account: RedditCredential?) async -> Bool {
    guard let account, await RedditAPI.shared.delete(fullname: fullname, account: account) else { return false }
    await MainActor.run {
      withAnimation { showDeleted() }
    }
    return true
  }

  @MainActor
  func showDeleted() {
    guard helioData?.thread?.removeLeaf(self) != true else { return }
    data?.markDeleted()
    helioData?.avatarImageRequest = nil
  }
}

@Observable
class CommentHelioData: Hashable {
  static func == (lhs: CommentHelioData, rhs: CommentHelioData) -> Bool {
    lhs.avatarImageRequest?.url == rhs.avatarImageRequest?.url
  }

  var avatarImageRequest: ImageRequest?
  var commentBodySize: CGSize = .zero
  var bodyAttr: NSAttributedString?
  var userCollapse: Bool?
  let startsCollapsed: Bool
  @ObservationIgnored weak var thread: CommentThread?

  init(startsCollapsed: Bool) {
    self.startsCollapsed = startsCollapsed
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(avatarImageRequest?.description)
    hasher.combine(commentBodySize)
  }
}

struct CommentData: GenericRedditEntityDataType {
  var subreddit_id: String?
  var subreddit: String?
  var likes: Bool?
  var replies: Either<String, Listing<CommentItem>>?
  var saved: Bool?
  var id: String
  var archived: Bool?
  var author = ""
  var created_utc: Double?
  var send_replies: Bool?
  var parent_id: String?
  var score: Int?
  var author_fullname: String?
  var approved_by: String?
  var can_mod_post: Bool?
  var removed: Bool?
  var distinguished: String?
  var stickied: Bool?
  var mod_note: String?
  var collapsed: Bool?
  var body: RedditMarkdown = ""
  var top_awarded_type: String?
  var name: String?
  var is_submitter: Bool?
  var downs: Int?
  var body_html: String?
  var score_hidden: Bool?
  var permalink: String?
  var created: Double?
  var author_flair_text: String?
  var author_flair_richtext: [FlairRichtext]?
  var link_id: String?
  var link_title: String?
  var subreddit_name_prefixed: String?
  var depth: Int?
  var author_flair_background_color: String?
  var collapsed_because_crowd_control: String?
  var mod_reports: [[String]]?
  var num_reports: Int?
  var ups: Int?
  var helioSelecting: Bool? = false

  var identity: ThingID {
    ThingID(.comment, id)
  }

  var authorFlair: FlairLabel? {
    FlairLabel(author_flair_text, richtext: author_flair_richtext)
  }

  var badgeKit: BadgeKit {
    BadgeKit(
      numComments: 0,
      saved: saved ?? false,
      author: Author(author),
      authorFullname: author_fullname ?? "",
      userFlair: authorFlair,
      created: created ?? 0,
    )
  }

  func filled(author: RedditUser?, depth: Int, link: String?, subreddit: String?) -> CommentData {
    var data = self
    data.likes = likes ?? true
    data.ups = ups ?? 1
    data.author_fullname = author_fullname ?? author?.id.map { ThingID(.user, $0).fullname }
    data.created = created ?? Date.now.timeIntervalSince1970
    data.created_utc = created_utc ?? data.created
    data.depth = self.depth ?? depth
    data.link_id = link_id ?? link
    data.subreddit = self.subreddit ?? subreddit
    return data
  }

  mutating func markDeleted() {
    author = Author.deleted.label
    body = RedditMarkdown(author)
    author_fullname = nil
    author_flair_text = nil
    author_flair_richtext = nil
    distinguished = nil
    is_submitter = false
  }

  var displayedScore: Score? {
    ups.map { Score($0, isHidden: score_hidden == true) }
  }
}

extension CommentData: MarkableData {
  var voteTotal: Int {
    get { ups ?? 0 }
    set { ups = newValue }
  }

  var isSaved: Bool {
    get { saved ?? false }
    set { saved = newValue }
  }
}

enum CommentSortOption: Codable, CaseIterable, Identifiable, Defaults.Serializable {
  var id: String {
    self.rawVal.id
  }

  case confidence
  case new
  case top
  case controversial
  case old
  case random
  case qa
  case live

  var rawVal: SubListingSort {
    switch self {
    case .confidence:
      SubListingSort(icon: "flame", value: "confidence")
    case .new:
      SubListingSort(icon: "newspaper", value: "new")
    case .top:
      SubListingSort(icon: "trophy", value: "top")
    case .controversial:
      SubListingSort(icon: "figure.fencing", value: "controversial")
    case .old:
      SubListingSort(icon: "clock.arrow.circlepath", value: "old")
    case .random:
      SubListingSort(icon: "dice", value: "random")
    case .qa:
      SubListingSort(icon: "bubble.left.and.bubble.right", value: "qa")
    case .live:
      SubListingSort(icon: "dot.radiowaves.left.and.right", value: "live")
    }
  }
}
