import Defaults
import NukeUI
import SwiftUI

struct PostLinkCompactThumbPlaceholder: View, Equatable {
  var theme: PostLinkTheme.CompactSelftextPostLinkPlaceholderImg

  var body: some View {
    let scaledCompactModeThumbSize = scaledCompactModeThumbSize()
    Group {
      if theme.type == .helio {
        Image(systemName: "sun.max")
          .resizable()
      } else {
        Image(systemName: "square.text.square")
          .resizable()
      }
    }
    .scaledToFill()
    .padding(scaledCompactModeThumbSize * 0.075)
    .frame(scaledCompactModeThumbSize)
    .foregroundStyle(theme.color())
  }
}

struct PostLinkCompact: View, Equatable, Identifiable {
  @Environment(\.nav) private var nav
  @Environment(\.navColumn) private var navColumn
  @Environment(\.screenAccount) private var account
  static func == (lhs: PostLinkCompact, rhs: PostLinkCompact) -> Bool {
    lhs.post === rhs.post && lhs.helioData === rhs.helioData && lhs.theme == rhs.theme && lhs.contentWidth == rhs.contentWidth && lhs.defSettings == rhs.defSettings && lhs.veil == rhs.veil
  }

  let post: Post
  let helioData: PostHelioData
  weak var controller: UIViewController?
  var theme: SubPostsListTheme
  var showSub = false
  var secondary: Bool
  let contentWidth: CGFloat
  let defSettings: PostLinkDefSettings
  var veil: Sensitivity?

  var id: String {
    post.id
  }

  func markAsRead() async {
    let visitContext = Post.SeenVisitContext.current()
    Task(priority: .background) { await post.toggleSeen(true, visitContext: visitContext) }
  }

  func openPost() {
    nav.to(.reddit(.post(post)), from: navColumn)
  }

  func openSubreddit() {
    if let subName = post.data?.subreddit {
      nav.to(.reddit(.subFeed(Subreddit(name: subName))), from: navColumn)
    }
  }

  @ViewBuilder
  func mediaComponentCall(showURLInstead: Bool = false) -> some View {
    if let data = post.data, let extractedMedia = post.helioData?.extractedMedia {
      MediaPresenter(post: post, helioData: helioData, controller: controller, postTitle: data.title, badgeKit: data.badgeKit, avatarImageRequest: helioData.avatarImageRequest, markAsSeen: !defSettings.lightboxReadsPost ? nil : markAsRead, cornerRadius: theme.theme.mediaCornerRadius, showURLInstead: showURLInstead, media: extractedMedia, veil: veil, compact: true, contentWidth: helioData.postDimensions.mediaSize?.width ?? 0, maxMediaHeightScreenPercentage: defSettings.maxMediaHeightScreenPercentage)
        .allowsHitTesting(extractedMedia.isTappableInFeed(mediaTappable: defSettings.isMediaTappable, compact: true))
    }
  }

  @ViewBuilder
  func votesPiece() -> some View {
    if let data = post.data, defSettings.showVotesCluster {
      VotesCluster(votesKit: data.votesKit, voteAction: { await post.vote($0, account: account?.credential) }, vertical: true, showUpVoteRatio: defSettings.showUpVoteRatio)
    }
  }

  @ViewBuilder
  func mediaPiece() -> some View {
    if let originalURL {
      let thumbSize = scaledCompactModeThumbSize()
      PreviewLink(url: originalURL, compact: true, previewModel: .shared(originalURL, compact: true))
        .veiled(veil, smallIcon: true, size: CGSize(width: thumbSize, height: thumbSize))
    } else if post.helioData?.extractedMedia != nil {
      mediaComponentCall()
    } else if defSettings.compactMode.showPlaceholderThumbnail {
      PostLinkCompactThumbPlaceholder(theme: theme.theme.compactSelftextPostLinkPlaceholderImg).equatable()
    }
  }

  private var originalURL: URL? {
    guard let original = post.helioData?.crosspostOriginal?.data else { return nil }
    return RedditURLType.post(id: original.id, subreddit: original.subreddit).webURL
  }

  private var mediaBelowTitle: Bool {
    helioData.postDimensions.compactMediaBelowTitle
  }

  var body: some View {
    if let data = post.data {
      VStack(alignment: .leading, spacing: theme.theme.verticalElementsSpacing) {
        HStack(alignment: .top, spacing: theme.theme.verticalElementsSpacing) {
          if defSettings.compactMode.voteButtonsSide == .leading {
            votesPiece()
          }

          if defSettings.compactMode.thumbnailSide == .leading, !mediaBelowTitle {
            mediaPiece()
          }

          VStack(alignment: .leading, spacing: theme.theme.verticalElementsSpacing) {
            VStack(alignment: .leading, spacing: theme.theme.verticalElementsSpacing / 2) {
              PostLinkTitle(attrString: helioData.titleAttr, label: data.title, theme: theme.theme.titleText, size: helioData.postDimensions.titleSize, dimmed: theme.theme.unseenType == .fade && (data.helioSeen ?? false), dimmedColor: theme.theme.badge.statsText.color)
                .postTitleAccessibility(post: post, data: data, secondary: secondary, open: openPost)

              if let originalURL {
                OnlyURL(url: originalURL)
              }
              mediaComponentCall(showURLInstead: true)
            }

            if mediaBelowTitle {
              mediaPiece()
            }

            let newCommentsCount = helioData.seenCommentsCount == nil ? nil : data.num_comments - helioData.seenCommentsCount!
            BadgeView(avatarRequest: helioData.avatarImageRequest, showAuthorOnPostLinks: defSettings.showAuthor, saved: data.badgeKit.saved, usernameColor: nil, author: data.badgeKit.author, userFlair: data.badgeKit.userFlair, created: data.badgeKit.created, avatarURL: nil, theme: theme.theme.badge, commentsCount: formatBigNumber(data.badgeKit.numComments), newCommentsCount: newCommentsCount, score: data.displayedScore, likes: data.likes, openSub: !theme.theme.badge.avatar.visible && showSub ? openSubreddit : nil, subName: data.subreddit, onTapStats: openPost)

            if showSub, theme.theme.badge.avatar.visible {
              let subName = data.subreddit
              Button(action: openSubreddit) {
                Tag(subredditIconKit: nil, text: "r/\(subName)")
              }
              .buttonStyle(.plain)
            }
          }
          .frame(maxWidth: .infinity, alignment: .topLeading)

          if defSettings.compactMode.thumbnailSide == .trailing, !mediaBelowTitle {
            mediaPiece()
          }

          if defSettings.compactMode.voteButtonsSide == .trailing {
            votesPiece()
          }
        }
        .zIndex(1)
        .frame(maxWidth: .infinity, alignment: .topLeading)
      }
      .postLinkStyle(post: post, sub: helioData.subreddit, theme: theme.theme, secondary: secondary, readPostOnScroll: defSettings.readOnScroll)
      .swipyUI(onTap: openPost, actionsSet: defSettings.swipeActions, entity: post)
    }
  }
}
