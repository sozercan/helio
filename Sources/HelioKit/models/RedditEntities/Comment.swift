import CoreData
import Defaults
import Foundation
import NukeUI
import SwiftUI

typealias Comment = GenericRedditEntity<CommentData, CommentHelioData>

enum CommentParentElement {
  case post(Binding<[Comment]>)
  case comment(Comment)
}

extension Comment {
  convenience init(data: T, kind: ThingID.Kind = .comment, parent: [GenericRedditEntity<T, B>]? = nil) {
    self.init(identity: ThingID(kind, data.id), data: data)
    if let parent {
      self.parentHelio = parent
    }
    self.setupHelioData()

    if let replies = self.data?.replies {
      switch replies {
      case .first:
        break
      case let .second(listing):
        self.childrenHelio = listing.data?.children?.compactMap { x in
          if let innerData = x.data {
            return Comment(data: innerData, kind: Self.kind(x.kind), parent: self.childrenHelio)
          }
          return nil
        } ?? []
      }
    }
  }

  static func kind(_ listingKind: String?) -> ThingID.Kind {
    listingKind == ThingID.Kind.more.rawValue ? .more : .comment
  }

  var isMore: Bool {
    identity.kind == .more
  }

  func fetchItself() {
    let identity = identity
    Task(priority: .utility) {
      if let account = await ScreenAccount.selected?.credential, let data = await RedditInfoLoader.shared.comment(identity, account: account) {
        await MainActor.run {
          withAnimation {
            self.data = data
            if self.helioData == nil {
              self.setupHelioData()
            }
          }
        }
      }
    }
  }

  func setupHelioData() {
    self.helioData = .init()
  }

  static func initMultiple(datas: [ListingChild<T>], parent: [GenericRedditEntity<T, B>]? = nil) -> [Comment] {
    let comments = datas.compactMap { x in
      x.data.map { Comment(data: $0, kind: kind(x.kind), parent: parent) }
    }
    func walk(_ comments: [Comment], _ body: (Comment) -> Void) {
      for comment in comments {
        body(comment)
        walk(comment.childrenHelio, body)
      }
    }
    var ids: [String] = []
    walk(comments) { ids.append($0.id) }
    let context = PersistenceController.shared.primaryBGContext
    let fetchRequest = NSFetchRequest<CollapsedComment>(entityName: "CollapsedComment")
    fetchRequest.predicate = NSPredicate(format: "commentID IN %@", ids)
    let collapsedIDs = context.performAndWait { Set(((try? context.fetch(fetchRequest)) ?? []).compactMap(\.commentID)) }
    if !collapsedIDs.isEmpty {
      walk(comments) {
        if collapsedIDs.contains($0.id) {
          $0.data?.collapsed = true
        }
      }
    }
    return comments
  }

  func toggleCollapsed(_ collapsed: Bool? = nil, optimistic: Bool = false) {
    let newState = collapsed ?? !(data?.collapsed ?? false)
    if optimistic, data?.collapsed != newState {
      data?.collapsed = newState
    }

    let commentID = id
    let context = PersistenceController.shared.primaryBGContext
    let persist: () -> Bool = {
      let fetchRequest = NSFetchRequest<CollapsedComment>(entityName: "CollapsedComment")
      fetchRequest.predicate = NSPredicate(format: "commentID == %@", commentID as CVarArg)

      do {
        let results = try context.fetch(fetchRequest)

        if newState, results.isEmpty {
          let newCollapsedComment = CollapsedComment(context: context)
          newCollapsedComment.commentID = commentID
          try context.save()
        } else if !newState, !results.isEmpty {
          results.forEach(context.delete)
          try context.save()
        }
        return true
      } catch {
        context.rollback()
        print("Error fetching or updating data in Core Data: \(error)")
        return false
      }
    }

    if optimistic {
      context.perform {
        _ = persist()
      }
    } else {
      context.performAndWait {
        if persist() {
          data?.collapsed = newState
        }
      }
    }
  }

  func loadChildren(parent: CommentParentElement, postFullname: String, avatarSize: Double, post: Post?, sort: CommentSortOption = .confidence, account: RedditCredential?) async {
    if let account, isMore, let data, let count = data.count, let parentThing = data.parent_id.flatMap({ ThingID(fullname: $0) }), let childrenIDS = data.children {
      let actualID = id

      let childrensLimit = RedditAPI.moreChildrenLimit

      if let children = await RedditAPI.shared.fetchMoreReplies(comments: count > 0 || !childrenIDS.isEmpty ? Array(childrenIDS.prefix(childrensLimit)) : [parentThing.bareID], moreID: actualID, postFullname: postFullname, sort: sort, account: account) {
        let parentID = data.parent_id ?? ""

        let loadedComments: [Comment] = nestComments(children, parentID: parentID)

        Task(priority: .utility) { [loadedComments] in
          await RedditAPI.shared.updateCommentsWithAvatar(comments: loadedComments, avatarSize: avatarSize)
          await post?.saveMoreComments(comments: loadedComments)
        }

        await MainActor.run { [loadedComments] in
          switch parent {
          case let .comment(comment):
            if let index = comment.childrenHelio.firstIndex(where: { $0.id == id }) {
              withAnimation {
                if (self.data?.children?.count ?? 0) <= childrensLimit {
                  comment.childrenHelio.remove(at: index)
                } else {
                  self.data?.children?.removeFirst(childrensLimit)
                  if let _ = self.data?.count {
                    self.data?.count! -= children.count
                  }
                }
                comment.childrenHelio.insert(contentsOf: loadedComments, at: index)
              }
            }
          case let .post(postArr):
            if let index = postArr.wrappedValue.firstIndex(where: { $0.id == id }) {
              withAnimation {
                if (self.data?.children?.count ?? 0) <= childrensLimit {
                  postArr.wrappedValue.remove(at: index)
                } else {
                  self.data?.children?.removeFirst(childrensLimit)
                  if let _ = self.data?.count {
                    self.data?.count! -= children.count
                  }
                }
                postArr.wrappedValue.insert(contentsOf: loadedComments, at: index)
              }
            }
          }
        }
      }
    }
  }

  private static func mergedReplyData(
    serverComment: CommentData?,
    parentData: CommentData,
    parentID: String,
    author: RedditUser?,
    text: String,
  ) -> CommentData {
    let now = Double(Int(Date().timeIntervalSince1970))
    var newComment = serverComment ?? CommentData(id: UUID().uuidString)
    newComment.subreddit_id = newComment.subreddit_id ?? parentData.subreddit_id
    newComment.subreddit = newComment.subreddit ?? parentData.subreddit
    newComment.likes = newComment.likes ?? true
    newComment.saved = newComment.saved ?? false
    newComment.archived = newComment.archived ?? false
    newComment.count = newComment.count ?? 0
    if newComment.author?.isEmpty != false {
      newComment.author = author?.name ?? ""
    }
    newComment.parent_id = newComment.parent_id ?? parentID
    newComment.author_fullname = newComment.author_fullname ?? author?.id.map { ThingID(.user, $0).fullname }
    newComment.body = newComment.body ?? text
    newComment.downs = newComment.downs ?? 0
    newComment.created = newComment.created ?? now
    newComment.created_utc = newComment.created_utc ?? now
    newComment.link_id = newComment.link_id ?? parentData.link_id
    newComment.link_title = newComment.link_title ?? parentData.link_title
    newComment.subreddit_name_prefixed = newComment.subreddit_name_prefixed ?? parentData.subreddit_name_prefixed
    newComment.depth = newComment.depth ?? (parentData.depth ?? 0) + 1
    newComment.ups = newComment.ups ?? 1
    if newComment.name == nil, let serverID = serverComment?.id, !serverID.isEmpty {
      newComment.name = ThingID(.comment, serverID).fullname
    }
    return newComment
  }

  func reply(_ text: String, account: RedditCredential) async -> RedditAPI.CommentWriteResult {
    guard let fullname = data?.name else { return .failed }
    let result = await RedditAPI.shared.newReply(text, fullname, account: account)
    if case let .submitted(serverComment) = result, let data {
      let newComment = Self.mergedReplyData(serverComment: serverComment, parentData: data, parentID: fullname, author: account.user, text: text)
      await MainActor.run {
        withAnimation {
          childrenHelio.append(Comment(data: newComment))
        }
      }
    }
    return result
  }

  func saveToggle(account: RedditCredential?) async -> Bool {
    if let account, let data, let fullname = data.name {
      let prev = data.saved ?? false
      await MainActor.run {
        withAnimation {
          self.data?.saved = !prev
        }
      }
      let success = await RedditAPI.shared.save(!prev, id: fullname, account: account)
      if !success {
        await MainActor.run {
          withAnimation {
            self.data?.saved = prev
          }
        }
        return false
      }
      return true
    }
    return false
  }

  func vote(action: RedditAPI.VoteAction, account: RedditCredential?) async -> Bool {
    guard let account else { return false }
    let oldLikes = data?.likes
    let oldUps = data?.ups ?? 0
    var newAction = action
    newAction = action.boolVersion() == oldLikes ? .none : action
    await MainActor.run { [newAction] in
      withAnimation {
        data?.likes = newAction.boolVersion()
        data?.ups = oldUps + (action.boolVersion() == oldLikes ? oldLikes == nil ? 0 : -(Int(action.rawValue) ?? 0) : (Int(action.rawValue) ?? 1) * (oldLikes == nil ? 1 : 2))
      }
    }
    let result = await RedditAPI.shared.vote(newAction, id: fullname, account: account)
    if !result {
      await MainActor.run { [oldLikes] in
        withAnimation {
          data?.likes = oldLikes
          data?.ups = oldUps
        }
      }
    }
    return result
  }

  func edit(_ newBody: String, account: RedditCredential) async -> RedditAPI.CommentWriteResult {
    guard let name = data?.name else { return .failed }
    let result = await RedditAPI.shared.edit(fullname: name, newText: newBody, account: account)
    if case let .submitted(serverComment) = result {
      await MainActor.run {
        withAnimation {
          self.data?.body = serverComment?.body ?? newBody
        }
      }
    }
    return result
  }

  func del(account: RedditCredential?) async -> Bool {
    if let account, let name = data?.name {
      let result = await RedditAPI.shared.delete(fullname: name, account: account)
      if result, let parentHelio = self.parentHelio {
        let newParent = parentHelio.filter { $0.id != id }
        await MainActor.run {
          withAnimation {
            self.parentHelio = newParent
          }
        }
      }
      return result
    }
    return false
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

  func hash(into hasher: inout Hasher) {
    hasher.combine(avatarImageRequest?.description)
    hasher.combine(commentBodySize)
  }
}

struct CommentData: GenericRedditEntityDataType {
  var subreddit_id: String?
  var subreddit: String?
  var likes: Bool?
  var replies: Either<String, Listing<CommentData>>?
  var saved: Bool?
  var id: String
  var archived: Bool?
  var count: Int?
  var author: String?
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
  var body: String?
  var top_awarded_type: String?
  var name: String?
  var is_submitter: Bool?
  var downs: Int?
  var children: [String]?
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
  var helioAutoCollapsed: Bool? = false

  var identity: ThingID {
    ThingID(.comment, id)
  }

  var badgeKit: BadgeKit {
    BadgeKit(
      numComments: 0,
      ups: ups ?? 0,
      saved: saved ?? false,
      author: author ?? "",
      authorFullname: author_fullname ?? "",
      userFlair: author_flair_text ?? "",
      userFlairEmojis: FlairParser.emojiURLs(in: author_flair_richtext),
      created: created ?? 0,
    )
  }

  var votesKit: VotesKit {
    VotesKit(ups: ups ?? 0, ratio: 0, likes: likes, id: id, scoreHidden: score_hidden == true)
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
