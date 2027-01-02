import HelioCore
import SwiftUI

struct PostLinkNormalSelftext: View, Equatable {
  var selftext: RedditMarkdown?
  var theme: ThemeText
  var body: some View {
    if let selftext {
      Text(selftext.excerpt).lineLimit(3)
        .contentFont(theme.size, theme.weight.t)
        .foregroundColor(theme.color())
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
  }
}

struct PostLinkNormal: View, Equatable, Identifiable {
  @Environment(\.nav) private var nav
  @Environment(\.navPlace) private var navPlace
  @Environment(\.screenAccount) private var account
  static func == (lhs: PostLinkNormal, rhs: PostLinkNormal) -> Bool {
    lhs.post === rhs.post && lhs.helioData === rhs.helioData && lhs.contentWidth == rhs.contentWidth && lhs.secondary == rhs.secondary && lhs.defSettings == rhs.defSettings && lhs.theme == rhs.theme && lhs.veil == rhs.veil
  }

  let post: Post
  let helioData: PostHelioData
  var theme: SubPostsListTheme
  var showSub = false
  var secondary = false
  let contentWidth: CGFloat
  let defSettings: PostLinkDefSettings
  var veil: Sensitivity?

  var id: String {
    post.id
  }

  func markAsRead() async {
    post.markRead()
  }

  func openPost() {
    nav.to(.post(post), from: navPlace)
  }

  func openSubreddit() {
    if let subName = post.data?.subreddit {
      withAnimation {
        nav.to(.feed(Subreddit(name: subName)), from: navPlace)
      }
    }
  }

  @ViewBuilder
  func mediaComponentCall() -> some View {
    if let data = post.data {
      if let extractedMedia = helioData.extractedMedia {
        let fullBleed = isFullBleedMedia(extractedMedia, theme: theme.theme, secondary: secondary, compact: false)
        MediaPresenter(post: post, helioData: helioData, postTitle: data.title, badgeKit: data.badgeKit, avatarImageRequest: helioData.avatarImageRequest, markAsSeen: !defSettings.lightboxReadsPost ? nil : markAsRead, cornerRadius: fullBleed ? 0 : theme.theme.mediaCornerRadius, media: extractedMedia, veil: veil, isTappable: extractedMedia.isTappableInFeed(mediaTappable: defSettings.isMediaTappable, compact: false), compact: false, contentWidth: helioData.postDimensions.mediaSize?.width ?? 0, maxMediaHeightScreenPercentage: defSettings.maxMediaHeightScreenPercentage)
          .padding(.horizontal, fullBleed ? -theme.theme.innerPadding.horizontal : 0)
      } else if let original = helioData.crosspostOriginal, let originalHelioData = original.helioData {
        PostLink(
          post: original,
          helioData: originalHelioData,
          theme: theme,
          showSub: true,
          secondary: true,
          compact: false,
          contentWidth: contentWidth,
          defSettings: defSettings,
          veil: veil,
        )
        .background(Color.primary.opacity(0.05))
        .cornerRadius(theme.theme.mediaCornerRadius)
      }
    }
  }

  private var mediaSplitsText: Bool {
    defSettings.titlePosition == .top && (helioData.extractedMedia != nil || helioData.crosspostOriginal?.helioData != nil)
  }

  @ViewBuilder
  private func selftextPreview(_ data: PostData) -> some View {
    if defSettings.showSelfText, let selftext = data.selftext, !selftext.isEmpty {
      PostLinkNormalSelftext(selftext: selftext, theme: theme.theme.bodyText)
        .lineSpacing(theme.theme.linespacing)
    }
  }

  var body: some View {
    if let data = post.data {
      VStack(alignment: .leading, spacing: theme.theme.verticalElementsSpacing) {
        if theme.theme.showDivider, defSettings.dividerPosition == .top {
          SubsNStuffLine()
        }

        if defSettings.titlePosition == .bottom {
          mediaComponentCall()
        }

        VStack(alignment: .leading, spacing: theme.theme.verticalElementsSpacing / 2.5) {
          PostLinkTitle(attrString: helioData.titleAttr, label: data.title, theme: theme.theme.titleText, size: helioData.postDimensions.titleSize, dimmed: theme.theme.unseenType == .fade && post.isRead, dimmedColor: theme.theme.dimmedTitleColor)
            .postTitleAccessibility(post: post, data: data, secondary: secondary, open: openPost)

          if !mediaSplitsText {
            selftextPreview(data)
          }
        }

        if defSettings.titlePosition == .top {
          mediaComponentCall()
        }

        if mediaSplitsText {
          selftextPreview(data)
        }

        if theme.theme.showDivider, defSettings.dividerPosition == .bottom {
          SubsNStuffLine()
        }

        footer(data)
      }
      .postLinkStyle(post: post, sub: helioData.subreddit, theme: theme.theme, secondary: secondary, readPostOnScroll: defSettings.readOnScroll)
      .swipyUI(onTap: openPost, actionsSet: defSettings.swipeActions, entity: post)
    }
  }

  @ViewBuilder
  func footer(_ data: PostData) -> some View {
    let showsVotes = !secondary && defSettings.showVotesCluster
    let badge = BadgeView(avatarRequest: helioData.avatarImageRequest, showAuthorOnPostLinks: defSettings.showAuthor, saved: data.badgeKit.saved, usernameColor: nil, author: data.badgeKit.author, userFlair: data.badgeKit.userFlair, created: data.badgeKit.created, theme: theme.theme.badge, commentsCount: formatBigNumber(data.num_comments), newCommentsCount: post.newCommentsCount, score: showsVotes ? nil : data.displayedScore, likes: data.likes, openSub: showSub ? openSubreddit : nil, subName: data.subreddit, onTapStats: openPost, upvoteRatio: defSettings.showUpVoteRatio ? data.upvote_ratio : nil, namesYieldWidth: showsVotes)
    if showsVotes {
      RowOrStack {
        badge
        HStack(spacing: 0) {
          PostLinkMoreMenu(post: post)
          VotesCluster(votesKit: data.votesKit, voteAction: { await post.vote($0, account: account?.credential) }, capsule: .feed, showUpVoteRatio: false)
        }
      }
    } else {
      HStack {
        badge
        Spacer(minLength: 8)
        if !secondary {
          PostLinkMoreMenu(post: post)
        }
      }
    }
  }
}

struct PostLinkMoreMenu: View {
  var post: Post

  var body: some View {
    Menu {
      PostLinkContext(post: post)
      if let permalink = post.data?.permalink {
        Button {
          ShareUtils.shareItem(item: "https://reddit.com\(permalink.escape.urlEncoded)")
        } label: { Label("Share", systemImage: "square.and.arrow.up") }
      }
    } label: {
      Image(systemName: "ellipsis")
        .font(.system(size: 17, weight: .medium))
        .foregroundStyle(.secondary)
        .frame(width: VoteButton.hitSize, height: VoteButton.hitSize)
        .contentShape(Rectangle())
        .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 10, style: .continuous).inset(by: 5))
    }
    .hoverEffect(.highlight)
    .accessibilityLabel("More")
  }
}
