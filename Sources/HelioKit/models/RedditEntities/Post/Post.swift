import Alamofire
import CoreData
import Defaults
import Foundation
import Nuke
import SwiftUI
import YouTubePlayerKit

typealias Post = GenericRedditEntity<PostData, PostHelioData>

extension Post {
  static var prefetcher = ImagePrefetcher(pipeline: ImagePipeline.shared, destination: .memoryCache, maxConcurrentRequestCount: 10)
  static var prefix = "t3"
  var selfPrefix: String {
    Self.prefix
  }

  convenience init(data: T, sub: Subreddit? = nil, contentWidth: Double = .screenW, secondary: Bool = false, theme: HelioTheme? = nil, fetchAvatar: Bool = true, fetchLinkMetadata: Bool? = nil) {
    let theme = theme ?? InMemoryTheme.shared.currentTheme
    let data = PostVoteSync.shared.reconciled(data, for: RedditCredentialsManager.selectedAccountID)
    self.init(data: data, typePrefix: "\(Post.prefix)_")
    setupHelioData(data: data, contentWidth: contentWidth, secondary: secondary, theme: theme, sub: sub, fetchAvatar: fetchAvatar, fetchLinkMetadata: fetchLinkMetadata)
  }

  convenience init(id: String, sub: Subreddit? = nil) {
    self.init(id: id, typePrefix: "\(Post.prefix)_")
    let newHelioData = PostHelioData()
    newHelioData.subreddit = sub
    self.helioData = newHelioData
  }

  convenience init(id: String, subID: String) {
    self.init(id: id, typePrefix: "\(Post.prefix)_")
    let newHelioData = PostHelioData()
    newHelioData._strongSubreddit = Subreddit(id: subID)
    self.helioData = newHelioData
  }

  func fetchItself() {
    let fullname = fullname
    Task(priority: .utility) {
      if let account = await ScreenAccount.selected?.credential, let data = await RedditInfoLoader.shared.post(fullname, account: account) {
        let data = PostVoteSync.shared.reconciled(data, for: account.id)
        await MainActor.run {
          withAnimation {
            self.data = data
            if self.helioData == nil {
              self.helioData = PostHelioData()
            }
            if self.helioData?.subreddit == nil {
              self.helioData?._strongSubreddit = Subreddit(id: data.subreddit)
            }
          }
        }
      }
    }
  }

  func layoutIfNeeded(contentWidth: Double? = nil) {
    guard let data, helioData?.layoutWidth ?? 0 == 0 else { return }
    setupHelioData(data: data, contentWidth: contentWidth, theme: InMemoryTheme.shared.currentTheme, sub: helioData?.subreddit)
  }

  static func isCompact(_ data: PostData, sub: Subreddit?) -> Bool {
    CachedDefaults[.SubredditFeedDefSettings].compactPerSubreddit[sub?.settingsKey ?? data.subreddit_id ?? ""] ?? CachedDefaults[.PostLinkDefSettings].compactMode.enabled
  }

  static func fetchesLinkMetadata(_ data: PostData, sub: Subreddit?) -> Bool {
    !PostLayout.isCanvas(sub?.settingsKey ?? data.subreddit_id ?? "", canvasSubreddits: CachedDefaults[.canvasSubreddits])
  }

  func shouldUpdateAvatarFamily(fetchAvatar: Bool) -> Bool {
    if fetchAvatar {
      return true
    }
    guard helioData != nil else { return false }
    return Self.avatarSubjects(for: [self]).contains { $0.helioData?.avatarImageRequest != nil }
  }

  func setupHelioData(data: PostData? = nil, contentWidth: Double? = nil, secondary: Bool = false, theme: HelioTheme, sub: Subreddit? = nil, fetchAvatar: Bool = true, fetchLinkMetadata: Bool? = nil) {
    let updateAvatarFamily = shouldUpdateAvatarFamily(fetchAvatar: fetchAvatar)
    let lastWidth = self.helioData?.layoutWidth ?? 0
    let contentWidth = contentWidth ?? (lastWidth > 0 ? lastWidth : .screenW)
    let textSize = ContentTextScale.dynamicTypeSize
    if let data = data ?? self.data {
      let compact = Post.isCompact(data, sub: sub)
      let fetchLinkMetadata = fetchLinkMetadata ?? (self.helioData?.deferredMediaShown == true || Post.fetchesLinkMetadata(data, sub: sub))
      if self.helioData == nil {
        self.helioData = .init()
      }
      self.helioData?.fetchesLinkMetadata = fetchLinkMetadata
      self.helioData?.deferredMedia = nil

      self.helioData?.permaURL = URL(string: "https://reddit.com\(data.permalink.urlEncoded)")

      var extractedMedia = mediaExtractor(compact: compact, contentWidth: contentWidth, data, theme: theme, fetchLinkMetadata: fetchLinkMetadata)
      var extractedMediaForcedNormal = compact ? mediaExtractor(compact: false, contentWidth: contentWidth, data, theme: theme, fetchLinkMetadata: fetchLinkMetadata) : extractedMedia

      switch extractedMedia {
      case let .streamable(streamable):
        if let streamableCached = Caches.streamable.get(key: streamable.cacheKey) {
          let sharedVideo = SharedVideo.get(url: streamableCached.url, size: streamableCached.size)

          extractedMedia = .video(sharedVideo)
          extractedMediaForcedNormal = .video(sharedVideo)
        } else {
          let resolve: () -> Void = { [weak self] in
            self?.resolveStreamable(streamable, contentWidth: contentWidth, secondary: secondary, theme: theme, sub: sub)
          }
          if fetchLinkMetadata, streamable.provider == .streamable {
            resolve()
          } else {
            self.helioData?.deferredMedia = resolve
          }
        }
      case .post, .comment, .user, .subreddit:
        if !fetchLinkMetadata {
          self.helioData?.deferredMedia = { [weak self] in
            self?.helioData?.extractedMediaForcedNormal?.loadLinkedEntity()
            if compact {
              self?.helioData?.extractedMedia?.loadLinkedEntity()
            }
          }
        }
      default:
        break
      }

      self.helioData?.extractedMedia = extractedMedia
      self.helioData?.extractedMediaForcedNormal = extractedMediaForcedNormal

      self.helioData?.postDimensions = getPostDimensions(post: self, helioData: self.helioData, columnWidth: contentWidth, secondary: secondary, rawTheme: theme, subId: sub?.settingsKey, dynamicTypeSize: textSize)
      self.helioData?.postDimensionsForcedNormal = getPostDimensions(post: self, helioData: self.helioData, columnWidth: contentWidth, secondary: secondary, rawTheme: theme, compact: false, dynamicTypeSize: textSize)
      self.helioData?.layoutWidth = contentWidth
      self.helioData?.layoutDynamicTypeSize = textSize
      self.helioData?.layoutWindowHeight = .screenH
      self.helioData?.layoutSecondary = secondary
      self.helioData?.layoutCompact = compact

      self.helioData?.titleAttr = createTitleTagsAttrString(titleTheme: theme.postLinks.theme.titleText, postData: data, textColor: theme.postLinks.theme.titleText.color.uiColor(), uncoloredFlair: theme.postLinks.theme.titleFlair, dynamicTypeSize: textSize)
      self.helioData?.layoutTitleStyle = theme.postLinks.theme.titleStyle

      if let sub {
        self.helioData?.subreddit = sub
      } else {
        self.helioData?._strongSubreddit = Subreddit(id: data.subreddit)
      }

      if updateAvatarFamily {
        Task(priority: .utility) {
          await RedditAPI.shared.updatePostsWithAvatar(posts: Self.avatarSubjects(for: [self]), avatarSize: theme.postLinks.theme.badge.avatar.size)
        }
      }
    }
  }

  static func extractFlairData(data: PostData, uncolored: PostLinkTheme.TitleFlair? = nil) -> PrependTag? {
    if let flair = data.link_flair_text, let cleansed = flairWithoutEmojis(str: flair), !cleansed.joined().isEmpty {
      if let bgColor = data.link_flair_background_color, !bgColor.isEmpty {
        let textColor = data.link_flair_text_color == "light" ? "FFFFFF" : "000000"
        return PrependTag(label: flair, bgColor: UIColor(hex: bgColor), textColor: UIColor(hex: textColor))
      }
      if let uncolored {
        return PrependTag(label: flair, bgColor: uncolored.background.uiColor(), textColor: uncolored.text.uiColor())
      }
      return PrependTag(label: flair, bgColor: UIColor(white: 0.5, alpha: 0.16), textColor: UIColor(white: 0.5, alpha: 1))
    }
    return nil
  }

  static func avatarSubjects(for posts: [Post]) -> [Post] {
    var subjects = posts
    var included = Set(posts.map(ObjectIdentifier.init))
    var index = 0
    while index < subjects.count {
      let post = subjects[index]
      for media in [post.helioData?.extractedMedia, post.helioData?.extractedMediaForcedNormal] {
        if case let .repost(repost) = media, included.insert(ObjectIdentifier(repost)).inserted {
          subjects.append(repost)
        }
      }
      index += 1
    }
    return subjects
  }

  static func initMultiple(datas: [T], sub: Subreddit? = nil, contentWidth: CGFloat = 0) -> [Post] {
    let context = PersistenceController.shared.container.newBackgroundContext()
    let fetchRequest = NSFetchRequest<SeenPost>(entityName: "SeenPost")
    fetchRequest.predicate = NSPredicate(format: "postID IN %@", datas.map(\.id))
    let theme = InMemoryTheme.shared.currentTheme

    if let results = (context.performAndWait { try? context.fetch(fetchRequest) }) {
      let seenByID = context.performAndWait {
        Dictionary(results.compactMap { seen in seen.postID.map { ($0, (numComments: Int(seen.numComments), comments: seen.seenComments)) } }, uniquingKeysWith: { first, _ in first })
      }

      let posts = Array(datas.enumerated()).concurrentMap { _, data in
        let seen = seenByID[data.id]
        let newPost = Post(data: data, sub: sub, contentWidth: contentWidth, theme: theme, fetchAvatar: false)
        newPost.data?.helioSeen = seen != nil

        if let seen {
          newPost.helioData?.seenCommentsCount = seen.numComments
          newPost.helioData?.seenComments = seen.comments
        }

        return newPost
      }

      Task(priority: .utility) {
        await RedditAPI.shared.updatePostsWithAvatar(posts: avatarSubjects(for: posts), avatarSize: theme.postLinks.theme.badge.avatar.size)
      }

      return posts
    }

    return []
  }

  private func resolveStreamable(_ streamable: StreamableExtracted, contentWidth: Double, secondary: Bool, theme: HelioTheme, sub: Subreddit?) {
    Task(priority: .utility) {
      let video = await self.loadStreamableMedia(streamable: streamable)
      let media: MediaExtractedType
      if let video {
        Caches.streamable.set(key: streamable.cacheKey, value: StreamableCached(url: video.url, size: video.size), expiresAt: Date().dateByAdding(1, .day).date)
        media = .video(video)
      } else if let fallbackURL = self.data.flatMap({ URL(string: $0.url) }) {
        media = .link(PreviewModel.shared(fallbackURL, compact: false, fetch: false))
      } else {
        return
      }

      await MainActor.run {
        withAnimation {
          self.helioData?.extractedMedia = media
          self.helioData?.extractedMediaForcedNormal = media

          let width = self.helioData?.layoutWidth ?? contentWidth
          let textSize = self.helioData?.layoutDynamicTypeSize ?? ContentTextScale.dynamicTypeSize
          let windowHeight = self.helioData.map { $0.layoutWindowHeight > 0 ? $0.layoutWindowHeight : .screenH } ?? .screenH
          self.helioData?.postDimensions = getPostDimensions(post: self, helioData: self.helioData, columnWidth: width, secondary: secondary, rawTheme: theme, subId: sub?.settingsKey, dynamicTypeSize: textSize, windowHeight: windowHeight)
          self.helioData?.postDimensionsForcedNormal = getPostDimensions(post: self, helioData: self.helioData, columnWidth: width, secondary: secondary, rawTheme: theme, compact: false, dynamicTypeSize: textSize, windowHeight: windowHeight)
        }
      }
    }
  }

  func loadStreamableMedia(streamable: StreamableExtracted) async -> SharedVideo? {
    if streamable.provider == .redgifs {
      return await RedgifsResolver.shared.video(id: streamable.shortCode)
    }
    guard !streamable.shortCode.isEmpty else { return nil }
    let response = await AF.request(
      "https://api.streamable.com/videos/\(streamable.shortCode)",
    ).validate().serializingDecodable(StreamableAPIResponse.self).response

    switch response.result {
    case let .success(data):
      if let playable = data.playableVideo {
        return SharedVideo.get(url: playable.url, size: playable.size)
      }
    case .failure:
      return nil
    }

    return nil
  }

  struct SeenVisitContext: Sendable {
    let accountID: UUID?
    let visitedAt: Date
    let clearGeneration: UInt64

    static func current() -> SeenVisitContext {
      let accountID = RedditCredentialsManager.selectedAccountID
      return SeenVisitContext(
        accountID: accountID,
        visitedAt: Date(),
        clearGeneration: RecentlyReadStore.shared.currentClearGeneration(for: accountID),
      )
    }
  }

  func toggleSeen(_ seen: Bool? = nil, optimistic: Bool = false, visitContext: SeenVisitContext? = nil) async {
    let context = PersistenceController.shared.primaryBGContext
    let captured = visitContext ?? SeenVisitContext.current()
    let capturedAccountID = captured.accountID
    let visitDate = captured.visitedAt
    let clearGeneration = captured.clearGeneration
    let postID = id
    let postDataSnapshot = self.data
    if seen == true {
      if let postDataSnapshot {
        RecentlyReadStore.shared.record(
          postID: postID,
          subreddit: postDataSnapshot.subreddit,
          title: postDataSnapshot.title,
          author: postDataSnapshot.author,
          accountID: capturedAccountID,
          now: visitDate,
          expectedClearGeneration: clearGeneration,
        )
      } else if let capturedAccountID {
        await MainActor.run {
          if let liveData = self.data {
            RecentlyReadStore.shared.record(
              postID: postID,
              subreddit: liveData.subreddit,
              title: liveData.title,
              author: liveData.author,
              accountID: capturedAccountID,
              now: visitDate,
              expectedClearGeneration: clearGeneration,
            )
          } else {
            self.helioData?.pendingRecentlyReadVisit = PostHelioData.PendingRecentlyReadVisit(
              accountID: capturedAccountID,
              visitedAt: visitDate,
              clearGeneration: clearGeneration,
            )
          }
        }
      }
    }
    if (self.data?.helioSeen ?? false) == seen {
      return
    }
    if optimistic {
      let prev = self.data?.helioSeen ?? false
      let new = seen == nil ? !prev : seen
      DispatchQueue.main.async {
        withAnimation {
          if prev != new {
            self.data?.helioSeen = new
          }
        }
      }
    }
    let shouldMarkSeen = seen == nil || seen == true
    let shouldClearSeen = seen == nil || seen == false
    let didChange: Bool? = await context.perform(schedule: .enqueued) {
      let fetchRequest = NSFetchRequest<SeenPost>(entityName: "SeenPost")
      fetchRequest.predicate = NSPredicate(format: "postID == %@", postID)
      fetchRequest.fetchLimit = 1
      guard let results = try? context.fetch(fetchRequest) else { return nil }
      if let foundPost = results.first {
        if shouldClearSeen {
          context.delete(foundPost)
          try? context.save()
          return false
        }
        return nil
      } else if shouldMarkSeen {
        let newSeenPost = SeenPost(context: context)
        newSeenPost.postID = postID
        try? context.save()
        return true
      }
      return nil
    }
    if !optimistic, let didChange {
      await MainActor.run {
        self.data?.helioSeen = didChange
      }
    }
    if didChange == true, seen != true, let postData = postDataSnapshot ?? self.data {
      RecentlyReadStore.shared.record(
        postID: postID,
        subreddit: postData.subreddit,
        title: postData.title,
        author: postData.author,
        accountID: capturedAccountID,
        now: visitDate,
        expectedClearGeneration: clearGeneration,
      )
    } else if didChange == false {
      RecentlyReadStore.shared.remove(
        postID: postID,
        accountID: capturedAccountID,
        expectedClearGeneration: clearGeneration,
        onlyIfNotNewerThan: visitDate,
      )
    }
  }

  func toggleFilterSubreddit(_ subreddit: String) async {
    UserCollectionsStore.shared.toggleFilteredSubreddit(subreddit)
  }

  func saveCommentsCount(numComments: Int) async {
    let context = PersistenceController.shared.primaryBGContext
    let postID = id
    let inserted: Bool? = await context.perform(schedule: .enqueued) {
      let fetchRequest = NSFetchRequest<SeenPost>(entityName: "SeenPost")
      fetchRequest.predicate = NSPredicate(format: "postID == %@", postID)
      fetchRequest.fetchLimit = 1
      guard let results = try? context.fetch(fetchRequest) else { return nil }
      if let seenPost = results.first {
        if seenPost.numComments != Int32(numComments) {
          seenPost.numComments = Int32(numComments)
          try? context.save()
        }
        return false
      } else {
        let newSeenPost = SeenPost(context: context)
        newSeenPost.postID = postID
        newSeenPost.numComments = Int32(numComments)
        try? context.save()
        return true
      }
    }
    guard let inserted else { return }
    await MainActor.run {
      if inserted, self.data?.helioSeen != true {
        self.data?.helioSeen = true
      }
      if self.helioData?.seenCommentsCount != numComments {
        self.helioData?.seenCommentsCount = numComments
      }
    }
  }

  static func mergeSeenCommentIDs(existing: String?, adding newIDs: [String]) -> String {
    var result = existing ?? ""
    var seen = Set(result.split(separator: ",").map(String.init))
    for id in newIDs where !id.isEmpty && seen.insert(id).inserted {
      result += "\(result.isEmpty ? "" : ",")\(id)"
    }
    return result
  }

  func saveSeenComments(comments: ListingData<CommentData>?) async {
    let context = PersistenceController.shared.primaryBGContext
    let newComments = self.getCommentIds(comments: comments)
    await persistSeenCommentIDs(newComments, in: context, delayUpdate: true)
  }

  func saveMoreComments(comments: [Comment]) async {
    let context = PersistenceController.shared.primaryBGContext
    let newComments = comments.compactMap { $0.data?.id }
    await persistSeenCommentIDs(newComments, in: context, delayUpdate: false)
  }

  private func persistSeenCommentIDs(_ newComments: [String], in context: NSManagedObjectContext, delayUpdate: Bool) async {
    let postID = id
    let finalSeen: String? = await context.perform(schedule: .enqueued) {
      let fetchRequest = NSFetchRequest<SeenPost>(entityName: "SeenPost")
      fetchRequest.predicate = NSPredicate(format: "postID == %@", postID)
      fetchRequest.fetchLimit = 1
      guard let seenPost = (try? context.fetch(fetchRequest))?.first else { return nil }
      let merged = Self.mergeSeenCommentIDs(existing: seenPost.seenComments, adding: newComments)
      if merged != seenPost.seenComments {
        seenPost.seenComments = merged
        try? context.save()
      }
      return merged
    }
    guard let finalSeen else { return }
    if delayUpdate {
      try? await Task.sleep(for: .seconds(1))
    }
    await MainActor.run {
      withAnimation {
        self.helioData?.seenComments = finalSeen
      }
    }
  }

  func getCommentIds(comments: ListingData<CommentData>?) -> [String] {
    var ids = [String]()

    if let children = comments?.children {
      for child in children {
        if child.kind == "more" {
          continue
        }

        if let commentId = child.data?.id {
          ids.append(commentId)
        }

        if let replies = child.data?.replies {
          switch replies {
          case .first:
            break
          case let .second(actualData):
            ids += getCommentIds(comments: actualData.data)
          }
        }
      }
    }

    return ids
  }

  func reply(_ text: String, account: RedditCredential, updateComments: (() -> Void)? = nil) async -> RedditAPI.CommentWriteResult {
    guard let fullname = data?.name else { return .failed }
    let result = await RedditAPI.shared.newReply(text, fullname, account: account)
    if case .submitted = result, let updateComments {
      await MainActor.run {
        withAnimation {
          updateComments()
        }
      }
    }
    return result
  }

  func refreshPost(
    account: RedditCredential,
    commentID: String? = nil,
    sort: CommentSortOption = .confidence,
    subreddit: String? = nil,
    full: Bool = true,
    prefetched: Task<Result<RedditAPI.FetchPostCommentsResponse, RequestFailure>, Never>? = nil,
    appliesDetails: @MainActor @escaping () -> Bool = { true },
  ) async -> Result<[Comment], RequestFailure> {
    guard let subreddit = data?.subreddit ?? subreddit else { return .failure(.unreadable) }
    let fetched = if let prefetched {
      await prefetched.value
    } else {
      await RedditAPI.shared.fetchPost(subreddit: subreddit, postID: id, commentID: commentID, sort: sort, account: account)
    }
    let response: RedditAPI.FetchPostCommentsResponse
    switch fetched {
    case let .success(answer): response = answer
    case let .failure(failure): return .failure(failure)
    }

    if full, let actualData = response.post {
      await MainActor.run {
        guard appliesDetails() else { return }
        var newData = actualData.data?.children?.first?.data.map { PostVoteSync.shared.reconciled($0, for: account.id) }
        if self.data?.helioSeen == true {
          newData?.helioSeen = true
        }
        self.data = newData
        PostVoteSync.shared.register(self, for: account.id)
        setupHelioData(data: newData, secondary: false, theme: InMemoryTheme.shared.currentTheme)
        if let newData, let pendingVisit = self.helioData?.pendingRecentlyReadVisit {
          self.helioData?.pendingRecentlyReadVisit = nil
          RecentlyReadStore.shared.record(
            postID: self.id,
            subreddit: newData.subreddit,
            title: newData.title,
            author: newData.author,
            accountID: pendingVisit.accountID,
            now: pendingVisit.visitedAt,
            expectedClearGeneration: pendingVisit.clearGeneration,
          )
        }
      }
    }

    if let data = response.comments?.data, let children = data.children {
      let comments = Comment.initMultiple(datas: children)
      Self.prewarmCommentMarkdown(comments)
      Task(priority: .background) { [weak self] in
        await self?.saveSeenComments(comments: data)
      }
      return .success(comments)
    }
    return .failure(.unreadable)
  }

  private static func prewarmCommentMarkdown(_ roots: [Comment], limit: Int = 40) {
    var count = 0
    func walk(_ comments: [Comment]) {
      for comment in comments {
        guard count < limit else { return }
        if let body = comment.data?.body, !body.isEmpty {
          _ = MarkdownUtil.markdownContent(body, showSpoiler: false)
          count += 1
        }
        if !(comment.data?.collapsed ?? false) {
          walk(comment.childrenHelio)
        }
      }
    }
    walk(roots)
  }

  func saveToggle(account: RedditCredential?) async -> Bool {
    if let account, let data {
      let prev = data.saved
      await MainActor.run {
        withAnimation {
          self.data?.saved = !prev
        }
      }
      let success = await RedditAPI.shared.save(!prev, id: data.name, account: account)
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

  func vote(_ action: RedditAPI.VoteAction, account: RedditCredential?) async -> Bool {
    guard let account else { return false }
    let oldLikes = data?.likes
    let oldUps = data?.ups ?? 0
    var newAction = action
    newAction = action.boolVersion() == oldLikes ? .none : action
    let vote = await MainActor.run { [newAction] in
      PostVoteSync.shared.register(self, for: account.id)
      let vote = PostVoteSync.shared.record(newAction.boolVersion(), for: id, by: account.id, replacing: oldLikes)
      withAnimation(.spring()) {
        data?.likes = newAction.boolVersion()
        data?.ups = oldUps + (action.boolVersion() == oldLikes ? oldLikes == nil ? 0 : -(Int(action.rawValue) ?? 0) : (Int(action.rawValue) ?? 1) * (oldLikes == nil ? 1 : 2))
        for copy in PostVoteSync.shared.shown(id, to: account.id) where copy !== self {
          copy.data = copy.data.map { PostVoteSync.applying(newAction.boolVersion(), to: $0) }
        }
      }
      return vote
    }
    let result = await RedditAPI.shared.vote(newAction, id: fullname, account: account)
    if result {
      PostVoteSync.shared.confirm(vote, for: id)
    } else {
      await MainActor.run {
        guard let fallback = PostVoteSync.shared.fail(vote, for: id) else { return }
        withAnimation(.spring()) {
          for post in PostVoteSync.shared.shown(id, to: account.id) {
            post.data = post.data.map { PostVoteSync.applying(fallback.likes, to: $0) }
          }
        }
      }
    }
    return result
  }

  @MainActor
  func joinVoteSync(_ sync: PostVoteSync = .shared, for accountID: UUID?) {
    sync.register(self, for: accountID)
    guard let data else { return }
    let reconciled = sync.reconciled(data, for: accountID)
    if reconciled.likes != data.likes || reconciled.ups != data.ups {
      self.data = reconciled
    }
  }
}
