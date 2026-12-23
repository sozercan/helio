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
    lhs.id == rhs.id && lhs.theme == rhs.theme && lhs.contentWidth == rhs.contentWidth && lhs.defSettings == rhs.defSettings && lhs.forceNSFW == rhs.forceNSFW
  }

  var id: String
  @Environment(\.contextPost) var post
  @Environment(\.contextSubreddit) var sub
  @Environment(\.contextPostHelioData) var helioData
  weak var controller: UIViewController?
  var theme: SubPostsListTheme
  var showSub = false
  var secondary: Bool
  let contentWidth: CGFloat
  let defSettings: PostLinkDefSettings
  var forceNSFW = false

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

  var over18: Bool {
    forceNSFW || (post.data?.over_18 ?? false)
  }

  @ViewBuilder
  func mediaComponentCall(showURLInstead: Bool = false) -> some View {
    if let data = post.data, let extractedMedia = post.helioData?.extractedMedia {
      MediaPresenter(helioData: helioData, controller: controller, postTitle: data.title, badgeKit: data.badgeKit, avatarImageRequest: helioData.avatarImageRequest, markAsSeen: !defSettings.lightboxReadsPost ? nil : markAsRead, cornerRadius: theme.theme.mediaCornerRadius, blurPostLinkNSFW: defSettings.blurNSFW, showURLInstead: showURLInstead, media: extractedMedia, over18: over18, compact: true, contentWidth: helioData.postDimensions.mediaSize?.width ?? 0, maxMediaHeightScreenPercentage: defSettings.maxMediaHeightScreenPercentage)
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
    if let extractedMedia = post.helioData?.extractedMedia {
      if case let .repost(repost) = extractedMedia, let repostData = repost.data, let url = URL(string: "https://reddit.com/r/\(repostData.subreddit)/comments/\(repost.id)") {
        let thumbSize = scaledCompactModeThumbSize()
        let repostNSFW = over18 || (repostData.over_18 ?? false)
        PreviewLink(url: url, compact: true, previewModel: .shared(url, compact: true))
          .nsfw(repostNSFW && defSettings.blurNSFW, smallIcon: true, size: CGSize(width: thumbSize, height: thumbSize))
      } else {
        mediaComponentCall()
      }
    } else if defSettings.compactMode.showPlaceholderThumbnail {
      PostLinkCompactThumbPlaceholder(theme: theme.theme.compactSelftextPostLinkPlaceholderImg).equatable()
    }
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

              if let extractedMedia = post.helioData?.extractedMedia {
                if case let .repost(repost) = extractedMedia, let repostData = repost.data, let url = URL(string: "https://reddit.com/r/\(repostData.subreddit)/comments/\(repost.id)") {
                  OnlyURL(url: url)
                }
                mediaComponentCall(showURLInstead: true)
              }
            }

            if mediaBelowTitle {
              mediaPiece()
            }

            let newCommentsCount = helioData.seenCommentsCount == nil ? nil : data.num_comments - helioData.seenCommentsCount!
            BadgeView(avatarRequest: helioData.avatarImageRequest, showAuthorOnPostLinks: defSettings.showAuthor, saved: data.badgeKit.saved, usernameColor: nil, author: data.badgeKit.author, userFlair: data.badgeKit.userFlair, userFlairEmojis: data.badgeKit.userFlairEmojis, created: data.badgeKit.created, avatarURL: nil, theme: theme.theme.badge, commentsCount: formatBigNumber(data.badgeKit.numComments), newCommentsCount: newCommentsCount, votesCount: data.displayedScore, likes: data.likes, openSub: !theme.theme.badge.avatar.visible && showSub ? openSubreddit : nil, subName: data.subreddit, onTapStats: openPost)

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
      .postLinkStyle(post: post, sub: sub, theme: theme.theme, secondary: secondary, readPostOnScroll: defSettings.readOnScroll)
      .swipyUI(onTap: openPost, actionsSet: defSettings.swipeActions, entity: post)
    }
  }
}
