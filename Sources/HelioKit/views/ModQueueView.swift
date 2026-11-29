import SwiftUI

struct ModerationMenuItems: View {
  enum Target {
    case post(Post)
    case comment(Comment)
  }

  var target: Target

  private var fullname: String? {
    switch target {
    case let .post(post): post.data?.name
    case let .comment(comment): comment.data?.name
    }
  }

  var body: some View {
    Button("Approve", systemImage: "checkmark.shield") { run(.approve) }
    Button("Remove", systemImage: "xmark.shield", role: .destructive) { run(.remove(spam: false)) }
    Button("Remove as Spam", systemImage: "exclamationmark.shield", role: .destructive) { run(.remove(spam: true)) }
    switch target {
    case let .post(post):
      let data = post.data
      Button(data?.locked == true ? "Unlock" : "Lock", systemImage: data?.locked == true ? "lock.open" : "lock") { run(.lock(data?.locked != true)) }
      Button(data?.stickied == true ? "Unpin" : "Pin to Top", systemImage: data?.stickied == true ? "pin.slash" : "pin") { run(.sticky(data?.stickied != true)) }
      Button(data?.distinguished == "moderator" ? "Undistinguish" : "Distinguish", systemImage: "checkmark.seal") { run(.distinguish(data?.distinguished != "moderator")) }
      Button(data?.over_18 == true ? "Unmark NSFW" : "Mark NSFW", systemImage: "18.circle") { run(.nsfw(data?.over_18 != true)) }
      Button(data?.spoiler == true ? "Unmark Spoiler" : "Mark Spoiler", systemImage: "eye.trianglebadge.exclamationmark") { run(.spoiler(data?.spoiler != true)) }
    case let .comment(comment):
      let data = comment.data
      Button(data?.distinguished == "moderator" ? "Undistinguish" : "Distinguish", systemImage: "checkmark.seal") { run(.distinguish(data?.distinguished != "moderator")) }
    }
  }

  private func run(_ action: RedditAPI.ModAction) {
    guard let fullname else { return }
    let target = target
    Task { @MainActor in
      guard await RedditAPI.shared.moderate(action, fullname: fullname) == .sent else { return }
      Self.apply(action, to: target)
    }
  }

  @MainActor
  static func apply(_ action: RedditAPI.ModAction, to target: Target) {
    switch target {
    case let .post(post):
      switch action {
      case .approve:
        let approver = RedditCredentialsManager.profile.user?.data?.name ?? post.data?.approved_by ?? ""
        post.data?.approved_by = approver
        post.data?.removed_by_category = nil
      case .remove:
        post.data?.removed_by_category = "moderator"
      case let .lock(on): post.data?.locked = on
      case let .sticky(on): post.data?.stickied = on
      case let .distinguish(on): post.data?.distinguished = on ? "moderator" : nil
      case let .nsfw(on): post.data?.over_18 = on
      case let .spoiler(on): post.data?.spoiler = on
      }
    case let .comment(comment):
      switch action {
      case .approve:
        let approver = RedditCredentialsManager.profile.user?.data?.name ?? comment.data?.approved_by ?? ""
        comment.data?.approved_by = approver
      case let .distinguish(on): comment.data?.distinguished = on ? "moderator" : nil
      case .remove, .lock, .sticky, .nsfw, .spoiler: break
      }
    }
  }
}

struct ModQueueView: View {
  @Environment(\.useTheme) private var selectedTheme

  func fetcher(_ after: String?, _ sorting: SubListingSortOption?, _ searchQuery: String?, _ flair: String?, _ context: FeedItemsManager<SubListingSortOption>.FetchContext) async -> ([RedditEntityType]?, String?)? {
    guard let (items, next) = await RedditAPI.shared.fetchModQueue(after: after, limit: context.limit, altCredential: context.credential), let items else { return nil }
    let entities: [RedditEntityType] = items.map { item in
      switch item {
      case let .first(post): .post(Post(data: post, contentWidth: context.contentWidth, fetchLinkMetadata: false))
      case let .second(comment): .comment(Comment(data: comment))
      }
    }
    return (entities, next)
  }

  var body: some View {
    RedditListingFeed(feedId: "mod-queue", showSubInPosts: true, title: String(localized: "Mod Queue"), theme: selectedTheme.lists.bg, fetch: fetcher, disableSearch: true)
  }
}
