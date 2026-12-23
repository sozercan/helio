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
  convenience init(data: T, account: RedditCredential.AuthorizationID?, sub: Subreddit? = nil, layoutScope: PostLayoutScope? = nil, contentWidth: Double = .screenW, secondary: Bool = false, theme: HelioTheme? = nil, fetchAvatar: Bool = true, fetchLinkMetadata: Bool? = nil) {
    let theme = theme ?? InMemoryTheme.shared.currentTheme
    let data = ThingMarks.shared.reconciled(data, for: account)
    self.init(identity: data.identity, data: data)
    let community = Feed(named: data.subreddit)
    self.helioData = PostHelioData(subreddit: sub.flatMap { $0.feed == community ? $0 : nil } ?? Subreddit(community), listing: layoutScope ?? sub.map { .feed($0.feed) })
    helioData?.account = account
    helioData?.read = ThingMarks.shared.read(id)
    setupHelioData(data: data, contentWidth: contentWidth, secondary: secondary, theme: theme, fetchAvatar: fetchAvatar, fetchLinkMetadata: fetchLinkMetadata)
    ThingMarks.shared.join(self, for: account)
  }

  convenience init(id: String, subreddit: String?) {
    self.init(identity: ThingID(.post, id))
    self.helioData = PostHelioData(subreddit: subreddit.map { Subreddit(name: $0) } ?? Subreddit(.all))
  }

  var subreddit: Subreddit {
    helioData?.subreddit ?? data.map { Subreddit(name: $0.subreddit) } ?? Subreddit(.all)
  }

  func fetchItself() {
    let identity = identity
    Task(priority: .utility) {
      if let account = await ScreenAccount.selected?.credential, let data = await RedditInfoLoader.shared.post(identity, account: account) {
        ThingMarks.shared.loadReads(of: [data])
        await MainActor.run {
          withAnimation {
            self.data = ThingMarks.shared.reconciled(data, for: account.authorizationID)
            self.joinCommunity(of: data)
            self.join(account.authorizationID)
          }
        }
      }
    }
  }

  @MainActor
  private func join(_ account: RedditCredential.AuthorizationID?) {
    ThingMarks.shared.join(self, for: account)
    helioData?.account = account
    helioData?.read = ThingMarks.shared.read(id)
  }

  private func joinCommunity(of data: PostData) {
    let community = Feed(named: data.subreddit)
    if let helioData, helioData.subreddit.feed == community {
      return
    }
    if let helioData {
      helioData.subreddit = Subreddit(community)
    } else {
      helioData = PostHelioData(subreddit: Subreddit(community))
    }
  }

  func layoutIfNeeded(contentWidth: Double? = nil) {
    guard let data, helioData?.layoutWidth ?? 0 == 0 else { return }
    setupHelioData(data: data, contentWidth: contentWidth, theme: InMemoryTheme.shared.currentTheme)
  }

  func shouldUpdateAvatarFamily(fetchAvatar: Bool) -> Bool {
    if fetchAvatar {
      return true
    }
    guard helioData != nil else { return false }
    return Self.avatarSubjects(for: [self]).contains { $0.helioData?.avatarImageRequest != nil }
  }

  func setupHelioData(data: PostData? = nil, contentWidth: Double? = nil, secondary: Bool = false, theme: HelioTheme, fetchAvatar: Bool = true, fetchLinkMetadata: Bool? = nil) {
    let updateAvatarFamily = shouldUpdateAvatarFamily(fetchAvatar: fetchAvatar)
    let lastWidth = self.helioData?.layoutWidth ?? 0
    let contentWidth = contentWidth ?? (lastWidth > 0 ? lastWidth : .screenW)
    let textSize = ContentTextScale.dynamicTypeSize
    if let data = data ?? self.data {
      joinCommunity(of: data)
      let layout = self.helioData?.layout ?? .large
      let compact = layout == .compact
      let fetchLinkMetadata = fetchLinkMetadata ?? (self.helioData?.deferredMediaShown == true || layout != .canvas)
      self.helioData?.fetchesLinkMetadata = fetchLinkMetadata

      self.helioData?.permaURL = URL(string: "https://reddit.com\(data.permalink.urlEncoded)")

      let extractedMedia = mediaExtractor(compact: compact, contentWidth: contentWidth, data, theme: theme, fetchLinkMetadata: fetchLinkMetadata)
      let extractedMediaForcedNormal = compact ? mediaExtractor(compact: false, contentWidth: contentWidth, data, theme: theme, fetchLinkMetadata: fetchLinkMetadata) : extractedMedia

      let previousMedia = self.helioData?.extractedMediaForcedNormal
      self.helioData?.extractedMedia = extractedMedia
      self.helioData?.extractedMediaForcedNormal = extractedMediaForcedNormal
      if case let .hosted(video) = previousMedia, video.state == .resolving {
        self.helioData?.updateHostedVideo(video)
      }
      self.helioData?.crosspostOriginal = Self.crosspostOriginal(of: data, account: self.helioData?.account, contentWidth: contentWidth, theme: theme, fetchLinkMetadata: fetchLinkMetadata)

      self.helioData?.postDimensions = getPostDimensions(post: self, helioData: self.helioData, columnWidth: contentWidth, secondary: secondary, rawTheme: theme, dynamicTypeSize: textSize)
      self.helioData?.postDimensionsForcedNormal = getPostDimensions(post: self, helioData: self.helioData, columnWidth: contentWidth, secondary: secondary, rawTheme: theme, compact: false, dynamicTypeSize: textSize)
      self.helioData?.layoutWidth = contentWidth
      self.helioData?.layoutDynamicTypeSize = textSize
      self.helioData?.layoutWindowHeight = .screenH
      self.helioData?.layoutSecondary = secondary
      self.helioData?.layoutCompact = compact

      self.helioData?.titleAttr = createTitleTagsAttrString(titleTheme: theme.postLinks.theme.titleText, postData: data, textColor: theme.postLinks.theme.titleText.color.uiColor(), uncoloredFlair: theme.postLinks.theme.titleFlair, dynamicTypeSize: textSize)
      self.helioData?.layoutTitleStyle = theme.postLinks.theme.titleStyle

      if fetchLinkMetadata, case let .hosted(video) = helioData?.extractedMedia, video.provider == .streamable, video.shouldResolve() {
        resolveHostedVideo(video)
      }

      if updateAvatarFamily {
        Task(priority: .utility) {
          await RedditAPI.shared.updatePostsWithAvatar(posts: Self.avatarSubjects(for: [self]), avatarSize: theme.postLinks.theme.badge.avatar.size)
        }
      }
    }
  }

  static func crosspostOriginal(of data: PostData, account: RedditCredential.AuthorizationID?, contentWidth: Double, theme: HelioTheme, fetchLinkMetadata: Bool) -> Post? {
    guard !data.is_self, let original = data.crosspostOriginal else { return nil }
    return Post(data: original, account: account, contentWidth: contentWidth, secondary: true, theme: theme, fetchAvatar: false, fetchLinkMetadata: fetchLinkMetadata)
  }

  static func extractFlairData(data: PostData, uncolored: PostLinkTheme.TitleFlair? = nil) -> PrependTag? {
    if let flair = data.linkFlair?.text {
      if let bgColor = data.link_flair_background_color, !bgColor.isEmpty {
        let textColor = data.link_flair_text_color == "light" ? "FFFFFF" : "000000"
        return PrependTag(label: flair, bgColor: UIColor(hex: bgColor), textColor: UIColor(hex: textColor))
      }
      return PrependTag(neutral: flair, uncolored: uncolored)
    }
    return nil
  }

  static func avatarSubjects(for posts: [Post]) -> [Post] {
    var subjects = posts
    var included = Set(posts.map(ObjectIdentifier.init))
    var index = 0
    while index < subjects.count {
      let post = subjects[index]
      if let original = post.helioData?.crosspostOriginal, included.insert(ObjectIdentifier(original)).inserted {
        subjects.append(original)
      }
      index += 1
    }
    return subjects
  }

  static func initMultiple(datas: [T], account: RedditCredential.AuthorizationID?, sub: Subreddit? = nil, layoutScope: PostLayoutScope? = nil, contentWidth: Double = .screenW, fetchLinkMetadata: Bool? = nil) -> [Post] {
    SubredditFeedDefSettings.learnSubredditNames(Dictionary(datas.compactMap { data in data.subreddit_id.flatMap { id in SubredditName(data.subreddit).map { (id, $0) } } }, uniquingKeysWith: { $1 }))
    ThingMarks.shared.loadReads(of: datas)
    let theme = InMemoryTheme.shared.currentTheme
    let posts = Array(datas.enumerated()).concurrentMap { _, data in
      Post(data: data, account: account, sub: sub, layoutScope: layoutScope, contentWidth: contentWidth, theme: theme, fetchAvatar: false, fetchLinkMetadata: fetchLinkMetadata)
    }
    Task(priority: .utility) {
      await RedditAPI.shared.updatePostsWithAvatar(posts: avatarSubjects(for: posts), avatarSize: theme.postLinks.theme.badge.avatar.size)
    }
    return posts
  }

  func loadDeferredMedia(now: Date = .now) {
    guard let helioData else { return }
    let alreadyShown = helioData.deferredMediaShown
    helioData.deferredMediaShown = true
    switch helioData.extractedMediaForcedNormal {
    case let .linked(link):
      if !alreadyShown, !helioData.fetchesLinkMetadata {
        link.load()
      }
    case let .hosted(video):
      if video.shouldResolve(at: now) {
        resolveHostedVideo(video)
      }
    default:
      break
    }
  }

  @discardableResult
  func resolveHostedVideo(_ video: HostedVideo, using resolve: @escaping (HostedVideo) async -> HostedVideo.Resolution = { await $0.resolve() }) -> Task<Void, Never> {
    var video = video
    video.state = .resolving
    helioData?.updateHostedVideo(video)
    return Task(priority: .utility) {
      switch await resolve(video) {
      case let .video(sharedVideo):
        Caches.streamable.set(key: video.cacheKey, value: StreamableCached(url: sharedVideo.url, size: sharedVideo.size), expiresAt: Date().dateByAdding(1, .day).date)
        video.state = .ready(sharedVideo)
      case let .failed(reason):
        video.state = .failed(reason, at: .now)
      }
      let resolved = video
      await MainActor.run {
        withAnimation {
          self.helioData?.updateHostedVideo(resolved)
          self.remeasure(theme: InMemoryTheme.shared.currentTheme)
        }
      }
    }
  }

  var isRead: Bool {
    helioData?.read != nil
  }

  var newCommentsCount: Int? {
    guard let data, let read = helioData?.read else { return nil }
    return data.num_comments - read.commentCount
  }

  @MainActor
  func markRead(_ read: Bool = true, now: Date = .now) {
    let history = RecentlyReadStore.shared
    let accountID = helioData?.account?.credentialID ?? RedditCredentialsManager.selectedAccountID
    guard read else {
      ThingMarks.shared.updateRead(id) { $0 = nil }
      ThingMarks.shared.showRead(id)
      history.remove(postID: id, accountID: accountID, now: now)
      return
    }
    let visit = PostHelioData.PendingVisit(accountID: accountID, visitedAt: now, clearGeneration: history.currentClearGeneration(for: accountID))
    if data == nil {
      helioData?.pendingVisit = visit
    } else {
      record(visit)
    }
  }

  @MainActor
  private func record(_ visit: PostHelioData.PendingVisit) {
    guard let data else { return }
    RecentlyReadStore.shared.record(postID: id, subreddit: data.subreddit, title: data.title, author: data.author, accountID: visit.accountID, now: visit.visitedAt, expectedClearGeneration: visit.clearGeneration)
    ThingMarks.shared.updateRead(id) { $0 = $0 ?? ReadMark(commentCount: data.num_comments) }
    ThingMarks.shared.showRead(id)
  }

  func toggleFilterSubreddit(_ subreddit: String) async {
    UserCollectionsStore.shared.toggleFilteredSubreddit(subreddit)
  }

  @MainActor
  func saveCommentsCount() {
    guard let count = data?.num_comments else { return }
    ThingMarks.shared.updateRead(id) { $0 = ReadMark(commentCount: count, commentIDs: $0?.commentIDs) }
    ThingMarks.shared.showRead(id)
  }

  static func mergeSeenCommentIDs(existing: String?, adding newIDs: [String]) -> String {
    var result = existing ?? ""
    var seen = Set(result.split(separator: ",").map(String.init))
    for id in newIDs where !id.isEmpty && seen.insert(id).inserted {
      result += "\(result.isEmpty ? "" : ",")\(id)"
    }
    return result
  }

  func saveSeenComments(_ ids: [String]) async {
    ThingMarks.shared.updateRead(id) { read in
      let seen = Self.mergeSeenCommentIDs(existing: read?.commentIDs, adding: ids)
      read?.commentIDs = seen
    }
    await ThingMarks.shared.showRead(id)
  }

  func getCommentIds(comments: ListingData<CommentData>?) -> [String] {
    var ids = [String]()

    if let children = comments?.children {
      for child in children {
        if Comment.kind(child.kind) == .more {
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
    commentID: ThingID? = nil,
    sort: CommentSortOption = .confidence,
    subreddit: String? = nil,
    full: Bool = true,
    prefetched: Task<Result<RedditAPI.FetchPostCommentsResponse, RequestFailure>, Never>? = nil,
    appliesDetails: @MainActor @escaping () -> Bool = { true },
  ) async -> Result<[Comment], RequestFailure> {
    let subreddit = data?.subreddit ?? subreddit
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
      let newData = actualData.data?.children?.first?.data
      if let newData {
        ThingMarks.shared.loadReads(of: [newData])
      }
      await MainActor.run {
        guard appliesDetails() else { return }
        self.data = newData.map { ThingMarks.shared.reconciled($0, for: account.authorizationID) }
        join(account.authorizationID)
        setupHelioData(data: self.data, secondary: false, theme: InMemoryTheme.shared.currentTheme)
        if let visit = self.helioData?.pendingVisit {
          self.helioData?.pendingVisit = nil
          record(visit)
        }
      }
    }

    if let data = response.comments?.data, let children = data.children {
      let comments = Comment.initMultiple(datas: children, account: account.authorizationID)
      Self.prewarmCommentMarkdown(comments)
      Task(priority: .background) { [weak self] in
        guard let self else { return }
        await saveSeenComments(getCommentIds(comments: data))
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
          body.content()
          count += 1
        }
        if !(comment.data?.collapsed ?? false) {
          walk(comment.childrenHelio)
        }
      }
    }
    walk(roots)
  }
}
