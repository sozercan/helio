import AVFoundation
import AVKit
import Defaults
import MarkdownUI
import SwiftUI

struct PostContent: View, Equatable {
  @Environment(\.nav) private var nav
  static func == (lhs: PostContent, rhs: PostContent) -> Bool {
    lhs.post.id == rhs.post.id
  }

  var post: Post
  var helioData: PostHelioData
  var forceCollapse: Bool = false
  var recordReadHistory: Bool = true
  @State private var collapsed = false
  @State private var showSpoiler = false
  @State private var shouldOfferInlineTranslation = false
  @State private var youTubePlayer = PageYouTubePlayer()
  @Default(.PostPageDefSettings) private var defSettings
  @Default(.SubredditFeedDefSettings) private var feedDefSettings
  @Environment(\.useTheme) private var selectedTheme
  @Environment(\.contentWidth) private var contentWidth
  @Environment(\.windowMetrics) private var windowMetrics
  @Environment(\.contentTypeSize) private var contentTypeSize

  @Environment(\.navColumn) private var navColumn

  func openSubreddit() {
    if let subName = post.data?.subreddit {
      nav.to(.reddit(.subFeed(Subreddit(id: subName))), from: navColumn)
    }
  }

  var body: some View {
    let postsTheme = selectedTheme.posts
    let isCollapsed = forceCollapse || collapsed
    let data = post.data ?? emptyPostData
    let veil = feedDefSettings.veil(for: data, blurNSFW: defSettings.blurNSFW, blurSpoilers: CachedDefaults[.PostLinkDefSettings].blurNSFW)
    let mediaVeil = veil == .nsfw ? nil : veil
    let hasHiddenSpoiler = !showSpoiler && MarkdownUtil.containsSpoiler(data.selftext ?? "")
    let translationSource = OnDeviceTranslation.postTranslationText(title: data.title, selftext: data.selftext)
    Group {
      if post.data == nil {
        VStack {
          ProgressView()
            .progressViewStyle(.circular)
            .containerRelativeFrame(.vertical) { height, _ in max(0, height - 200) }
            .frame(maxWidth: .infinity)
            .id("post-loading")
        }
      }

      Group {
        HStack {
          Text(data.title)
            .contentFont(postsTheme.titleText.size, .medium, relativeTo: .title)
            .accessibilityAddTraits(.isHeader)
            .foregroundColor(postsTheme.titleText.color())
            .fixedSize(horizontal: false, vertical: true)
            .collapsesOnTap($collapsed)
            .id("post-title")
            .onAppear {
              guard recordReadHistory else { return }
              let visitContext = Post.SeenVisitContext.current()
              Task { await post.toggleSeen(true, visitContext: visitContext) }
            }
            .listRowInsets(EdgeInsets(top: postsTheme.padding.vertical, leading: postsTheme.padding.horizontal, bottom: postsTheme.spacing / 2, trailing: selectedTheme.posts.padding.horizontal))

          if MarkdownUtil.containsSpoiler(data.selftext ?? "") {
            Spacer()
            SpoilerToggle(showSpoiler: $showSpoiler)
          }
        }

        if data.sensitivity.contains(.spoiler) {
          SpoilerTag()
            .id("post-spoiler")
            .listRowInsets(EdgeInsets(top: 0, leading: postsTheme.padding.horizontal, bottom: postsTheme.spacing / 2, trailing: postsTheme.padding.horizontal))
        }

        BadgeView(avatarRequest: helioData.avatarImageRequest, saved: data.badgeKit.saved, author: data.badgeKit.author, userFlair: data.badgeKit.userFlair, userFlairEmojis: data.badgeKit.userFlairEmojis, created: data.badgeKit.created, theme: postsTheme.badge, votesCount: data.displayedScore, likes: data.likes, openSub: openSubreddit, subName: data.subreddit, upvoteRatio: defSettings.showUpVoteRatio ? data.upvote_ratio : nil, bylineStyle: true)
          .id("post-badge")
          .listRowInsets(EdgeInsets(top: 0, leading: postsTheme.padding.horizontal, bottom: postsTheme.spacing / 2, trailing: postsTheme.padding.horizontal))

        Group {
          if !isCollapsed {
            VStack(spacing: 0) {
              VStack(spacing: selectedTheme.posts.spacing) {
                if let layout = post.pageLayout(contentWidth: contentWidth, theme: selectedTheme, windowHeight: windowMetrics.size.height), let pageMedia = layout.media {
                  let extractedMedia = youTubePlayer.owning(pageMedia)
                  let feedTheme = selectedTheme.postLinks.theme
                  let fullBleedInset = isFullBleedMedia(extractedMedia, theme: feedTheme, secondary: false, compact: false) ? feedTheme.innerPadding.horizontal * 2 : 0
                  MediaPresenter(helioData: helioData, fullPage: true, pageMediaSize: layout.mediaSize, controller: nil, postTitle: data.title, badgeKit: data.badgeKit, avatarImageRequest: helioData.avatarImageRequest, markAsSeen: {}, cornerRadius: selectedTheme.postLinks.theme.mediaCornerRadius, media: extractedMedia, veil: mediaVeil, compact: false, contentWidth: (layout.mediaSize?.width ?? 0) - fullBleedInset, maxMediaHeightScreenPercentage: CachedDefaults[.PostLinkDefSettings].maxMediaHeightScreenPercentage)
                    .environment(\.lightBoxPostEntity, post)

                  if case let .repost(repost) = pageMedia, let repostHelioData = repost.helioData, let repostSub = repostHelioData.subreddit {
                    PostLink(id: repost.id, controller: nil, theme: selectedTheme.postLinks, showSub: true, secondary: true, compactPerSubreddit: repostHelioData.layoutCompact ?? false, contentWidth: contentWidth, veil: mediaVeil)
                      .background(Color.primary.opacity(0.05))
                      .cornerRadius(selectedTheme.postLinks.theme.mediaCornerRadius)
                      .environment(\.contextPost, repost)
                      .environment(\.contextSubreddit, repostSub)
                      .environment(\.contextPostHelioData, repostHelioData)
                  }
                }

                if let poll = data.poll_data, !poll.normalizedOptions.isEmpty {
                  PostPollCard(poll: poll, permalink: data.permalink)
                }

                if !(data.selftext?.isEmpty ?? true) {
                  HStack {
                    Markdown(MarkdownUtil.markdownContent(data.selftext ?? "", showSpoiler: showSpoiler, mediaMetadata: data.media_metadata))
                      .markdownImageProvider(.helio)
                      .opensLinksInItsColumn()
                      .markdownTheme(.helioMarkdown(fontSize: ContentTextScale.size(selectedTheme.posts.bodyText.size, dynamicTypeSize: contentTypeSize), lineSpacing: selectedTheme.posts.linespacing, textSelection: true, quoteText: selectedTheme.posts.quoteText, linkText: selectedTheme.posts.linkText))
                      .fixedSize(horizontal: false, vertical: true)

                    Spacer()
                  }
                  .collapsesOnTap($collapsed)
                }

                if !hasHiddenSpoiler, shouldOfferInlineTranslation {
                  InlineTranslationView(sourceText: translationSource)
                    .id(translationSource)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
              }
              .veiled(veil == .nsfw ? veil : nil)
            }
          } else {
            Text("*Collapsed...*").foregroundStyle(.secondary).font(.caption)
              .frame(maxWidth: .infinity, alignment: .leading)
              .collapsesOnTap($collapsed)
          }
        }
        .id("post-content")
        .listRowInsets(EdgeInsets(top: postsTheme.spacing / 2, leading: postsTheme.padding.horizontal, bottom: postsTheme.spacing / 2, trailing: postsTheme.spacing / 2))
      }

      SubsNStuffLine()
        .id("post-flair-divider")
        .listRowInsets(EdgeInsets(top: 0, leading: postsTheme.padding.horizontal, bottom: postsTheme.commentsDistance / 2, trailing: postsTheme.padding.horizontal))
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .multilineTextAlignment(.leading)
    .relayoutPosts({ pageOwnedCrosspost.map { [$0] } ?? [] }, contentWidth: contentWidth, theme: selectedTheme, secondary: true)
    .task(id: ObjectIdentifier(post)) { post.joinVoteSync() }
    .task(id: "\(OnDeviceTranslation.targetLanguageCode())|\(hasHiddenSpoiler ? "1" : "0")|\(translationSource)") {
      guard !hasHiddenSpoiler else {
        shouldOfferInlineTranslation = false
        return
      }
      let source = translationSource
      let preferred = Locale.preferredLanguages
      let offer = await Task.detached(priority: .utility) {
        OnDeviceTranslation.shouldOfferInlineTranslation(for: source, preferredLanguages: preferred)
      }.value
      guard !Task.isCancelled else { return }
      shouldOfferInlineTranslation = offer
    }
  }

  private var pageOwnedCrosspost: Post? {
    guard case let .repost(embedded) = post.helioData?.pageLayout?.media else { return nil }
    return embedded
  }
}

private extension View {
  func collapsesOnTap(_ collapsed: Binding<Bool>) -> some View {
    contentShape(Rectangle())
      .onTapGesture { withAnimation(.smooth) { collapsed.wrappedValue.toggle() } }
  }
}
