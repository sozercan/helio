import Defaults
import MarkdownUI
import NukeUI
import SwiftUI

struct CommentLinkContentPreview: View {
  var showReplies = true
  var arrowKinds: [ArrowKind]
  var indentLines: Int?
  var lineLimit: Int?
  var post: Post?
  var comment: Comment
  var avatarsURL: [String: String]?
  @Environment(\.contentWidth) private var contentWidth
  var body: some View {
    if let helioData = comment.helioData {
      VStack(alignment: .leading, spacing: 0) {
        CommentLinkContent(isPreview: true, showReplies: showReplies, arrowKinds: arrowKinds, indentLines: indentLines, lineLimit: lineLimit, post: post, comment: comment, helioData: helioData, avatarsURL: avatarsURL)
      }
      .padding(.vertical, 12)
      .frame(width: contentWidth)
      .fixedSize()
    }
  }
}

struct CommentLinkContent: View {
  static let indentLineContentSpacing: Double = 4
  static let indentLinesSpacing: Double = 6

  var disableBG = false
  var highlightID: String?
  @Environment(\.commentSearchFocusID) private var searchFocusID
  var seenComments: String?
  var isPreview = false
  var showReplies = true
  var arrowKinds: [ArrowKind]
  var indentLines: Int?
  var lineLimit: Int?
  var post: Post?
  var comment: Comment
  var helioData: CommentHelioData
  var avatarsURL: [String: String]?
  var hiddenReplyCount = 0
  var collapseAutoModerator: Bool?
  var commentSwipeActions: SwipeActionsSet?

  @State private var offsetX: CGFloat = 0
  @State private var highlight = false
  @State private var showSpoiler = false
  @State private var showAbsoluteTimestamp = false
  @State private var fallbackSwipeActions: SwipeActionsSet?

  @Environment(\.useTheme) private var selectedTheme
  @Environment(\.contentTypeSize) private var dynamicTypeSize

  @State private var autoCollapsing = false
  @Environment(\.revealComment) private var revealComment
  @State private var voteHapticTrigger = 0

  var body: some View {
    let theme = selectedTheme.comments
    let resolvedSwipeActions = commentSwipeActions ?? fallbackSwipeActions ?? CachedDefaults[.CommentLinkDefSettings].swipeActions
    let selectable = (comment.data?.helioSelecting ?? false)
    let horPad = theme.theme.innerPadding.horizontal
    let bars = !theme.theme.indentColors.isEmpty

    if let data = comment.data {
      let collapsed = data.collapsed ?? false
      let barDepth = bars ? (indentLines ?? data.depth ?? 0) : nil
      let authorSize = ContentTextScale.size(theme.theme.badge.authorText.size, relativeTo: .meta, dynamicTypeSize: dynamicTypeSize)
      let statsSize = ContentTextScale.size(theme.theme.badge.statsText.size, relativeTo: .meta, dynamicTypeSize: dynamicTypeSize)
      let headerLineHeight = max(authorSize * 1.25, theme.theme.badge.avatar.visible ? theme.theme.badge.avatar.size : 0)
      let headerTopPad = max(0, theme.theme.innerPadding.vertical + (data.depth == 0 ? -theme.theme.cornerRadius : theme.theme.repliesSpacing))
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: CommentLinkContent.indentLineContentSpacing) {
          if !bars, data.depth != 0, indentLines != 0 {
            HStack(alignment: .bottom, spacing: CommentLinkContent.indentLinesSpacing) {
              let shapes = Array(1 ... Int(indentLines ?? data.depth ?? 1))
              ForEach(shapes, id: \.self) { i in
                if arrowKinds.indices.contains(i - 1) {
                  let actualArrowKind = arrowKinds[i - 1]
                  Arrows(kind: actualArrowKind, offset: theme.theme.innerPadding.vertical + theme.theme.repliesSpacing)
                }
              }
            }
          }
          HStack(spacing: 8) {
            if bars {
              CommentHeaderLine(data: data, avatarRequest: helioData.avatarImageRequest, isOP: (post?.data?.author ?? "") == data.author, unseen: seenComments == nil ? false : !seenComments!.contains(data.id), theme: theme.theme)
            } else if let author = data.author {
              BadgeView(avatarRequest: helioData.avatarImageRequest, saved: data.badgeKit.saved, unseen: seenComments == nil ? false : !seenComments!.contains(data.id), usernameColor: (post?.data?.author ?? "") == author ? Color.green : nil, author: data.badgeKit.author, userFlair: data.badgeKit.userFlair, userFlairEmojis: data.badgeKit.userFlairEmojis, created: data.badgeKit.created, theme: theme.theme.badge, commentTheme: theme.theme, subName: data.subreddit ?? post?.data?.subreddit)
            }

            Spacer()

            if data.saved ?? false {
              Image(systemName: "bookmark.fill")
                .fontSize(14)
                .foregroundColor(.green)
                .transition(.scale.combined(with: .opacity))
                .accessibilityLabel("Saved")
            }

            if selectable {
              HStack(spacing: 2) {
                Circle()
                  .fill(.white)
                  .frame(width: 8, height: 8)
                Text("SELECTING")
              }
              .fontSize(13, .medium)
              .foregroundColor(.white)
              .padding(.horizontal, 6)
              .padding(.vertical, 1)
              .background(.orange, in: Capsule(style: .continuous))
              .onTapGesture { withAnimation { comment.data?.helioSelecting = false } }
            }

            if bars {
              if collapsed, hiddenReplyCount > 0 {
                Text("+\(formatBigNumber(hiddenReplyCount))")
                  .contentFont(theme.theme.badge.statsText.size, .medium, relativeTo: .meta)
                  .foregroundStyle(theme.theme.badge.statsText.color())
                  .padding(.horizontal, 6)
                  .background(theme.theme.loadMoreBackground(), in: Capsule(style: .continuous))
                  .accessibilityLabel("\(hiddenReplyCount) hidden \(hiddenReplyCount == 1 ? "reply" : "replies")")
              }
              if !selectable, !isPreview {
                Menu {
                  CommentLinkActions(comment: comment, data: data)
                } label: {
                  Image(systemName: "ellipsis")
                    .contentFont(theme.theme.badge.statsText.size, .semibold, relativeTo: .meta)
                    .foregroundStyle(theme.theme.badge.statsText.color())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .accessibilityLabel("Comment actions")
                .padding(.horizontal, -8)
                .padding(.vertical, -11)
              }
              Text(showAbsoluteTimestamp ? absoluteTimestamp(Int(data.badgeKit.created)) : timeSince(Int(data.badgeKit.created)))
                .contentFont(theme.theme.badge.statsText.size, theme.theme.badge.statsText.weight.t, relativeTo: .meta)
                .foregroundStyle(theme.theme.badge.statsText.color())
                .accessibilityLabel(showAbsoluteTimestamp ? absoluteTimestamp(Int(data.badgeKit.created)) : spokenTimeSince(Int(data.badgeKit.created)))
                .onTapGesture {
                  showAbsoluteTimestamp.toggle()
                }
            } else if let ups = data.ups {
              HStack(alignment: .center, spacing: 4) {
                Button {
                  voteHapticTrigger += 1
                  Task {
                    _ = await comment.vote(action: .up)
                  }
                } label: {
                  Image(systemName: "arrow.up")
                    .foregroundStyle(theme.theme.badge.voteColor(data.likes == true ? true : nil, neutral: .gray))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Upvote")

                let downup = Int(ups)
                Text(data.score_hidden == true ? " " : formatBigNumber(downup))
                  .accessibilityLabel(data.score_hidden == true ? "Score hidden" : "\(downup) points")
                  .foregroundStyle(theme.theme.badge.voteColor(data.likes, neutral: .gray))
                  .contentTransition(.numericText())
                  .contentFont(14, .semibold, relativeTo: .meta)

                Button {
                  voteHapticTrigger += 1
                  Task {
                    _ = await comment.vote(action: .down)
                  }
                } label: {
                  Image(systemName: "arrow.down")
                    .foregroundStyle(theme.theme.badge.voteColor(data.likes == false ? false : nil, neutral: .gray))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Downvote")
              }
              .appSensoryFeedback(.impact(weight: .medium), trigger: voteHapticTrigger)
              .contentFont(14, .medium, relativeTo: .meta)
              .padding(.horizontal, 6)
              .padding(.vertical, 2)
              .background(Capsule(style: .continuous).fill(.secondary.opacity(0.1)))
              .allowsHitTesting(!collapsed)
              .scaleEffect(1)

              if collapsed {
                HStack(spacing: 2) {
                  Image(systemName: "eye.slash.fill")
                  if hiddenReplyCount > 0 {
                    Text("+\(formatBigNumber(hiddenReplyCount))")
                  }
                }
                .contentFont(14, .medium, relativeTo: .meta)
                .foregroundStyle(Color.secondaryText)
                .allowsHitTesting(false)
              }
            }
          }
          .accessibilityElement(children: .combine)
          .accessibilityAddTraits(.isButton)
          .accessibilityValue(collapsed ? "Collapsed" : "Expanded")
          .accessibilityAction(.default) { comment.toggleCollapsed(optimistic: true) }
          .accessibilityActions {
            if bars {
              Button(showAbsoluteTimestamp ? "Show relative timestamp" : "Show exact timestamp") {
                showAbsoluteTimestamp.toggle()
              }
            }
            CommentLinkActions(comment: comment, data: data)
          }
          .padding(.top, headerTopPad)
          .opacity(collapsed && !bars ? 0.5 : 1)
          .contentShape(Rectangle())
          .offset(x: offsetX)
          .animation(motionAware(draggingAnimation), value: offsetX)
          .swipyUI(
            controlledDragAmount: $offsetX,
            controlledIsSource: false,
            onTap: { comment.toggleCollapsed(optimistic: true) },
            actionsSet: resolvedSwipeActions,
            entity: comment,
            skipAnimation: true,
          )
        }
        .padding(.horizontal, bars ? 0 : horPad)
        .frame(height: (bars ? headerLineHeight : max((authorSize * 1.2) + (statsSize * 1.2) + 2, theme.theme.badge.avatar.size)) + headerTopPad, alignment: .leading)
        .padding(.bottom, bars && collapsed ? theme.theme.innerPadding.vertical : 0)
        .commentDepthBar(barDepth, theme: theme.theme, top: max(0, headerTopPad - 2), bottom: collapsed ? 8 : 0, separator: true)
        .clipped()
        .onAppear {
          let shouldCollapseAutoMod = collapseAutoModerator ?? CachedDefaults[.CommentsSectionDefSettings].collapseAutoModerator
          let autoModNotice = shouldCollapseAutoMod && data.depth == 0 && data.author == "AutoModerator"
          let blockedAuthor = !isPreview && HiddenContent.shared.isBlocked(data.author)
          guard autoModNotice || blockedAuthor, searchFocusID == nil, data.helioAutoCollapsed != true else { return }
          comment.data?.helioAutoCollapsed = true
          guard !collapsed else { return }
          autoCollapsing = true
          if autoModNotice {
            comment.toggleCollapsed(optimistic: true)
          } else {
            comment.data?.collapsed = true
          }
        }
        .id("\(data.id)-header\(isPreview ? "-preview" : "")")

        if !collapsed {
          HStack(spacing: CommentLinkContent.indentLineContentSpacing) {
            if !bars, data.depth != 0, indentLines != 0 {
              HStack(alignment: .bottom, spacing: CommentLinkContent.indentLinesSpacing) {
                let shapes = Array(1 ... Int(indentLines ?? data.depth ?? 1))
                ForEach(shapes, id: \.self) { i in
                  if arrowKinds.indices.contains(i - 1) {
                    let actualArrowKind = arrowKinds[i - 1]
                    Arrows(kind: actualArrowKind.child)
                  }
                }
              }
              .mask(Rectangle())
            }
            if let body = data.body {
              VStack {
                Group {
                  if lineLimit != nil {
                    Text(body)
                      .lineLimit(lineLimit)
                  } else {
                    HStack {
                      Markdown(MarkdownUtil.markdownContent(body, showSpoiler: showSpoiler))
                        .markdownImageProvider(.helio)
                        .opensLinksInItsColumn()
                        .markdownTheme(.helioMarkdown(fontSize: ContentTextScale.size(theme.theme.bodyText.size, dynamicTypeSize: dynamicTypeSize), lineSpacing: theme.theme.linespacing, textSelection: selectable, quoteText: theme.theme.quoteText, linkText: theme.theme.linkText))
                        .fixedSize(horizontal: false, vertical: true)

                      if MarkdownUtil.containsSpoiler(body) {
                        Spacer()
                        SpoilerToggle(showSpoiler: $showSpoiler)
                      }
                    }
                  }
                }
                .contentFont(theme.theme.bodyText.size, theme.theme.bodyText.weight.t)
                .foregroundColor(theme.theme.bodyText.color())
              }
              .accessibilityActions { CommentLinkActions(comment: comment, data: data) }
              .offset(x: offsetX)
              .animation(motionAware(draggingAnimation), value: offsetX)
              .swipyUI(
                offsetYAction: -15,
                controlledDragAmount: $offsetX,
                onTap: {
                  if !selectable {
                    comment.toggleCollapsed(optimistic: true)
                  }
                },
                actionsSet: resolvedSwipeActions,
                entity: comment,
                skipAnimation: true,
              )
              .frame(maxWidth: .infinity, alignment: .topLeading)
              .padding(.top, theme.theme.bodyAuthorSpacing)
              .padding(.bottom, bars ? theme.theme.innerPadding.vertical : max(0, theme.theme.innerPadding.vertical + (data.depth == 0 && comment.childrenHelio.isEmpty ? -theme.theme.cornerRadius : theme.theme.innerPadding.vertical)))
              .contentShape(Rectangle())
            } else {
              Spacer()
            }
          }
          .padding(.horizontal, bars ? 0 : horPad)
          .commentDepthBar(barDepth, theme: theme.theme, bottom: 8)
          .mask(Color.black.padding(.top, -(data.depth != 0 ? 42 : 30)).padding(.bottom, -8))
          .transition(.identity)
          .id("\(data.id)-body\(isPreview ? "-preview" : "")")
        }
      }
      .clipped()
      .onChange(of: collapsed) { _, nowCollapsed in
        guard nowCollapsed, !autoCollapsing else {
          autoCollapsing = false
          return
        }
        guard !isPreview, let revealComment else { return }
        let id = comment.id
        Task { @MainActor in revealComment(id) }
      }
      .background(Color.accentColor.opacity(highlight || (searchFocusID != nil && searchFocusID == comment.id) ? 0.2 : 0))
      .background(showReplies ? theme.theme.bg() : .clear)
      .onAppear {
        if commentSwipeActions == nil {
          let latestSwipeActions = CachedDefaults[.CommentLinkDefSettings].swipeActions
          if fallbackSwipeActions != latestSwipeActions {
            fallbackSwipeActions = latestSwipeActions
          }
        }
        if var specificID = highlightID {
          specificID = specificID.hasPrefix("t1_") ? String(specificID.dropFirst(3)) : specificID
          if specificID == data.id {
            withAnimation { highlight = true }
          }
          doThisAfter(0.1) {
            withAnimation(.easeOut(duration: 4)) { highlight = false }
          }
        }
      }
      .contextMenu {
        if !selectable, !isPreview {
          CommentLinkActions(comment: comment, data: data)
        }
      } preview: {
        CommentLinkContentPreview(showReplies: showReplies, arrowKinds: arrowKinds, indentLines: indentLines, lineLimit: lineLimit, post: post, comment: comment, avatarsURL: avatarsURL)
          .id("\(data.id)-preview")
      }
    } else {
      Text("oops")
    }
  }
}

struct CommentLinkActions: View {
  @Environment(\.nav) private var nav
  @Environment(\.replyModal) private var replies
  var comment: Comment
  var data: CommentData

  static let swipeActions = allCommentSwipeActions.filter { $0.id != SelectTextCommentAction().id }

  var body: some View {
    ForEach(Self.swipeActions) { action in
      let active = action.active(comment)
      if action.enabled(comment) {
        Button {
          ReplyModalInstance.$source.withValue(replies) {
            Task(priority: .background) {
              await action.action(comment)
            }
          }
        } label: {
          Label(active ? "Undo \(action.label.lowercased())" : action.label, systemImage: active ? action.icon.active : action.icon.normal)
            .foregroundStyle(action.bgColor.normal == "353439" ? action.color.normal == "FFFFFF" ? Color.blue : Color.hex(action.color.normal) : Color.hex(action.bgColor.normal))
        }
      }
    }

    if let body = data.body, !body.isEmpty {
      Button {
        nav.present(.selectText(body))
      } label: { Label("Select Text", systemImage: "selection.pin.in.out") }

      Button {
        nav.present(.translateText(body))
      } label: { Label("Translate", systemImage: "translate") }
    }

    if let permalink = data.permalink {
      Button {
        ShareUtils.shareItem(item: "https://reddit.com\(permalink.escape.urlEncoded)")
      } label: { Label("Share", systemImage: "square.and.arrow.up") }
    }

    if data.can_mod_post == true {
      Menu {
        ModerationMenuItems(target: .comment(comment))
      } label: {
        Label("Moderate", systemImage: "shield.lefthalf.filled")
      }
    }

    if let author = data.author, PostModerationMenu.canBlock(author: author) {
      Button("Tag u/\(author)…", systemImage: "tag") {
        nav.present(.userTag(author))
      }
    }
  }
}

struct SpoilerToggle: View {
  @Binding var showSpoiler: Bool

  var body: some View {
    Button {
      withAnimation {
        showSpoiler.toggle()
      }
    } label: {
      Image(systemName: showSpoiler ? "eye.slash.fill" : "eye.fill")
    }
    .buttonStyle(.plain)
    .hoverEffect(.highlight)
    .accessibilityLabel(showSpoiler ? "Hide spoilers" : "Show spoilers")
  }
}

struct CommentHeaderLine: View {
  @Environment(\.nav) private var nav
  @Environment(\.navColumn) private var navColumn
  var data: CommentData
  var avatarRequest: ImageRequest?
  var isOP: Bool
  var unseen: Bool
  var theme: CommentTheme

  var body: some View {
    let badge = theme.badge
    HStack(alignment: .center, spacing: 6) {
      if badge.avatar.visible, let author = data.author {
        AvatarView(saved: data.saved ?? false, avatarImgRequest: avatarRequest, userID: author, theme: badge.avatar)
      }

      if let author = data.author {
        Button {
          nav.to(.reddit(.user(User(id: author))), from: navColumn)
        } label: {
          Text(author)
            .contentFont(badge.authorText.size, badge.authorText.weight.t, relativeTo: .meta)
            .foregroundStyle(author == "[deleted]" ? .red : isOP ? badge.subColor() : badge.authorText.color())
            .lineLimit(1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isOP ? "u/\(author), OP" : "u/\(author)")

        if let tag = UserTags.shared.tag(for: author) {
          UserTagChip(tag: tag, fontSize: badge.authorText.size)
        }
      }

      if unseen {
        PostLinkGlowDot(unseenType: .dot(theme.unseenDot), seen: false, badge: true).equatable()
      }

      if let flair = data.author_flair_text, !FlairParser.parse(flair).isEmpty {
        UserFlair(flair: flair, emojiURLs: FlairParser.emojiURLs(in: data.author_flair_richtext), flairText: badge.flairText, flairBackground: badge.flairBackground).equatable()
      }

      if let ups = data.ups {
        BadgeStat(icon: data.likes == false ? "arrow.down" : "arrow.up", text: data.score_hidden == true ? "–" : formatBigNumber(ups), label: data.score_hidden == true ? "Score hidden" : "\(formatBigNumber(ups)) points\(data.likes == nil ? "" : data.likes == true ? ", upvoted" : ", downvoted")")
          .contentFont(badge.statsText.size, badge.statsText.weight.t, relativeTo: .meta)
          .foregroundStyle(badge.voteColor(data.likes, neutral: badge.statsText.color()))
      }
    }
  }
}
