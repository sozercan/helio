import Defaults
import MarkdownUI
import SwiftUI

extension ScreenState {
  var postPresentation: PostPresentation {
    keep { PostPresentation() }.model
  }
}

@Observable
final class PostPresentation {
  var collapsed = false
  var mediaExpanded = false
  var showSpoiler = false
  let translation = InlineTranslationState()
}

struct PostContent: View, Equatable {
  @Environment(\.nav) private var nav
  static func == (lhs: PostContent, rhs: PostContent) -> Bool {
    lhs.post.id == rhs.post.id && lhs.showsScore == rhs.showsScore
  }

  var post: Post
  var helioData: PostHelioData
  var forceCollapse: Bool = false
  var recordReadHistory: Bool = true
  var showsScore = true
  @Bindable var presentation = PostPresentation()
  @State private var shouldOfferInlineTranslation = false
  @State private var youTubePlayer = PageYouTubePlayer()
  @Default(.PostPageDefSettings) private var defSettings
  @Default(.SubredditFeedDefSettings) private var feedDefSettings
  @Default(.PostLinkDefSettings) private var postLinkDefSettings
  @Environment(\.useTheme) private var selectedTheme
  @Environment(\.contentWidth) private var contentWidth
  @Environment(\.windowMetrics) private var windowMetrics
  @Environment(\.contentTypeSize) private var contentTypeSize
  @Environment(\.isBesideFeedPane) private var isBesideFeedPane
  @Environment(\.duoShowsMedia) private var mediaInViewer

  @Environment(\.navPlace) private var navPlace

  func openSubreddit() {
    if let subName = post.data?.subreddit {
      nav.to(.feed(Subreddit(name: subName)), from: navPlace)
    }
  }

  private func markSeen() {
    guard recordReadHistory else { return }
    post.markRead()
  }

  var body: some View {
    let postsTheme = selectedTheme.posts
    Group {
      HStack {
        if let data = post.data {
          Text(data.title)
            .contentFont(postsTheme.titleText.size, .medium, relativeTo: .title)
            .accessibilityAddTraits(.isHeader)
            .foregroundColor(postsTheme.titleText.color())
            .fixedSize(horizontal: false, vertical: true)
            .collapsesOnTap($presentation.collapsed)

          if data.selftext?.hasSpoiler == true {
            Spacer()
            SpoilerToggle(showSpoiler: $presentation.showSpoiler)
          }
        } else {
          ProgressView()
            .progressViewStyle(.circular)
            .containerRelativeFrame(.vertical) { height, _ in max(0, height - 200) }
            .frame(maxWidth: .infinity)
        }
      }
      .id("post-title")
      .onAppear(perform: markSeen)
      .listRowInsets(EdgeInsets(top: postsTheme.padding.vertical, leading: postsTheme.padding.horizontal, bottom: postsTheme.spacing / 2, trailing: postsTheme.padding.horizontal))

      if let data = post.data {
        details(data)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .multilineTextAlignment(.leading)
  }

  private var surface: PostSurface {
    PostSurface(width: contentWidth, windowHeight: windowMetrics.size.height, displayScale: windowMetrics.displayScale, capsMediaHeight: postLinkDefSettings.maxMediaHeightScreenPercentage.isCap)
  }

  private var mediaStrip: PostMediaStrip.Summary? {
    isBesideFeedPane && helioData.rowShowsMedia && !presentation.mediaExpanded ? PostMediaStrip.Summary(helioData.extractedMedia) : nil
  }

  @ViewBuilder
  private func details(_ data: PostData) -> some View {
    let postsTheme = selectedTheme.posts
    let isCollapsed = forceCollapse || presentation.collapsed
    let veil = feedDefSettings.veil(for: data, blurNSFW: defSettings.blurNSFW, blurSpoilers: postLinkDefSettings.blurNSFW)
    let mediaVeil = veil == .nsfw ? nil : veil
    let hasHiddenSpoiler = !presentation.showSpoiler && data.selftext?.hasSpoiler == true
    let translationSource = OnDeviceTranslation.postTranslationText(title: data.title, selftext: data.selftext)
    Group {
      Group {
        if data.sensitivity.contains(.spoiler) {
          SpoilerTag()
            .id("post-spoiler")
            .listRowInsets(EdgeInsets(top: 0, leading: postsTheme.padding.horizontal, bottom: postsTheme.spacing / 2, trailing: postsTheme.padding.horizontal))
        }

        BadgeView(avatarRequest: helioData.avatarImageRequest, saved: data.badgeKit.saved, author: data.badgeKit.author, userFlair: data.badgeKit.userFlair, created: data.badgeKit.created, theme: postsTheme.badge, score: showsScore ? data.displayedScore : nil, likes: data.likes, openSub: openSubreddit, subName: data.subreddit, upvoteRatio: defSettings.showUpVoteRatio ? data.upvote_ratio : nil, bylineStyle: true)
          .id("post-badge")
          .listRowInsets(EdgeInsets(top: 0, leading: postsTheme.padding.horizontal, bottom: postsTheme.spacing / 2, trailing: postsTheme.padding.horizontal))

        Group {
          if !isCollapsed {
            VStack(spacing: 0) {
              VStack(spacing: selectedTheme.posts.spacing) {
                if mediaInViewer {
                  EmptyView()
                } else if let mediaStrip, mediaVeil == nil {
                  PostMediaStrip(summary: mediaStrip) {
                    withAnimation(.smooth) { presentation.mediaExpanded = true }
                  }
                  .frame(width: getPostContentWidth(contentWidth: contentWidth, theme: selectedTheme))
                } else if let layout = post.pageLayout(on: surface, theme: selectedTheme) {
                  if let pageMedia = layout.media {
                    let extractedMedia = youTubePlayer.owning(pageMedia)
                    let feedTheme = selectedTheme.postLinks.theme
                    let fullBleedInset = isFullBleedMedia(extractedMedia, theme: feedTheme, secondary: false, compact: false) ? feedTheme.innerPadding.horizontal * 2 : 0
                    MediaPresenter(post: post, helioData: helioData, fullPage: true, pageMediaSize: layout.mediaSize, postTitle: data.title, badgeKit: data.badgeKit, avatarImageRequest: helioData.avatarImageRequest, markAsSeen: {}, cornerRadius: selectedTheme.postLinks.theme.mediaCornerRadius, media: extractedMedia, veil: mediaVeil, compact: false, contentWidth: (layout.mediaSize?.width ?? 0) - fullBleedInset, maxMediaHeightScreenPercentage: CachedDefaults[.PostLinkDefSettings].maxMediaHeightScreenPercentage)
                      .environment(\.lightBoxPostEntity, post)
                  }

                  if let original = layout.crosspostOriginal, let originalHelioData = original.helioData {
                    PostLink(post: original, helioData: originalHelioData, theme: selectedTheme.postLinks, showSub: true, secondary: true, compact: originalHelioData.layoutCompact ?? false, contentWidth: contentWidth, veil: mediaVeil)
                      .background(Color.primary.opacity(0.05))
                      .cornerRadius(selectedTheme.postLinks.theme.mediaCornerRadius)
                  }
                }

                if let poll = data.poll_data, !poll.normalizedOptions.isEmpty {
                  PostPollCard(poll: poll, permalink: data.permalink)
                }

                if let selftext = data.selftext, !selftext.isEmpty {
                  HStack {
                    Markdown(selftext.content(showSpoiler: presentation.showSpoiler, mediaMetadata: data.media_metadata))
                      .markdownImageProvider(.helio)
                      .opensLinksInItsColumn()
                      .markdownTheme(.helioMarkdown(fontSize: ContentTextScale.size(selectedTheme.posts.bodyText.size, dynamicTypeSize: contentTypeSize), lineSpacing: selectedTheme.posts.linespacing, textSelection: true, quoteText: selectedTheme.posts.quoteText, linkText: selectedTheme.posts.linkText))
                      .fixedSize(horizontal: false, vertical: true)

                    Spacer()
                  }
                  .collapsesOnTap($presentation.collapsed)
                }

                if !hasHiddenSpoiler, shouldOfferInlineTranslation {
                  InlineTranslationView(sourceText: translationSource, saved: presentation.translation)
                    .id(translationSource)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
              }
              .veiled(veil == .nsfw ? veil : nil)
            }
          } else {
            Text("*Collapsed...*").foregroundStyle(.secondary).font(.caption)
              .frame(maxWidth: .infinity, alignment: .leading)
              .collapsesOnTap($presentation.collapsed)
              .accessibilityAddTraits(.isButton)
          }
        }
        .id("post-content")
        .listRowInsets(EdgeInsets(top: postsTheme.spacing / 2, leading: postsTheme.padding.horizontal, bottom: postsTheme.spacing / 2, trailing: postsTheme.spacing / 2))
      }

      SubsNStuffLine()
        .id("post-flair-divider")
        .listRowInsets(EdgeInsets(top: 0, leading: postsTheme.padding.horizontal, bottom: postsTheme.commentsDistance / 2, trailing: postsTheme.padding.horizontal))
    }
    .relayoutPosts({ [post.helioData?.pageLayout?.crosspostOriginal].compactMap(\.self) }, contentWidth: contentWidth, theme: selectedTheme, secondary: true)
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
}

private extension View {
  func collapsesOnTap(_ collapsed: Binding<Bool>) -> some View {
    contentShape(Rectangle())
      .onTapGesture { withAnimation(.smooth) { collapsed.wrappedValue.toggle() } }
  }
}
