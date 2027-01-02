import Foundation
import NukeUI
import SwiftUI

struct UserFlair: View, Equatable {
  let flair: FlairLabel
  let flairText: ThemeText
  let flairBackground: ColorSchemes<ThemeColor>

  var body: some View {
    HStack(alignment: .center, spacing: 3) {
      ForEach(Array(flair.segments.enumerated()), id: \.offset) { _, segment in
        switch segment {
        case let .text(text):
          Text(text).contentFont(flairText.size, flairText.weight.t, relativeTo: .meta)
            .lineLimit(1)
            .foregroundStyle(flairText.color())
        case let .emoji(name, url):
          LazyImage(url: url) { state in
            if let image = state.image {
              image.resizable().scaledToFit()
                .accessibilityLabel(name.replacingOccurrences(of: "_", with: " "))
            }
          }
          .frame(width: max(12, flairText.size + 2), height: max(12, flairText.size + 2))
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(name.replacingOccurrences(of: "_", with: " "))
        }
      }
    }
    .padding(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
    .background(flairBackground())
    .cornerRadius(4.0)
    .allowsHitTesting(false)
  }
}

struct BadgeKit: Equatable {
  let numComments: Int
  let saved: Bool
  let author: Author
  let userFlair: FlairLabel?
  let created: Double
}

struct BadgeView: View, Equatable {
  @Environment(\.nav) private var nav
  @Environment(\.navPlace) private var navPlace
  static let authorStatsSpacing: Double = 6
  static func == (lhs: BadgeView, rhs: BadgeView) -> Bool {
    lhs.author == rhs.author && lhs.saved == rhs.saved && lhs.avatarRequest?.url == rhs.avatarRequest?.url && lhs.theme == rhs.theme && lhs.commentsCount == rhs.commentsCount && lhs.newCommentsCount == rhs.newCommentsCount && lhs.score == rhs.score && lhs.likes == rhs.likes && lhs.userFlair == rhs.userFlair && lhs.subName == rhs.subName
      && lhs.showAuthorOnPostLinks == rhs.showAuthorOnPostLinks && lhs.unseen == rhs.unseen && lhs.usernameColor == rhs.usernameColor && lhs.created == rhs.created && lhs.upvoteRatio == rhs.upvoteRatio && lhs.bylineStyle == rhs.bylineStyle && lhs.namesYieldWidth == rhs.namesYieldWidth
  }

  var avatarRequest: ImageRequest?
  var showAuthorOnPostLinks = true
  var saved = false
  var unseen = false
  var usernameColor: Color?
  var author: Author
  var userFlair: FlairLabel?
  var created: Double
  var theme: BadgeTheme
  var commentTheme: CommentTheme?
  var commentsCount: String?
  var newCommentsCount: Int?
  var score: Score?
  var likes: Bool?
  var openSub: (() -> Void)?
  var onOpenAuthor: (() -> Void)?
  var subName: String?
  var onTapStats: (() -> Void)?
  var upvoteRatio: Double?
  var bylineStyle = false
  var namesYieldWidth = false
  @State private var showAbsoluteTimestamp = false
  @Environment(\.contentTypeSize) private var contentTypeSize

  private func openUser() {
    if let profile = author.profile {
      onOpenAuthor?()
      nav.to(profile, from: navPlace)
    }
  }

  var body: some View {
    let showAvatar = theme.avatar.visible
    let defaultIconColor = theme.statsText.color()
    let showSubName = openSub != nil && subName != nil
    let namesCanShrink = !contentTypeSize.isAccessibilitySize && !(showSubName && theme.forceSubsAsTags)
    let showsFirstLine = showAuthorOnPostLinks || (showSubName && !theme.forceSubsAsTags)
    HStack(spacing: theme.spacing) {
      if showAvatar {
        AvatarView(saved: saved, avatarImgRequest: avatarRequest, author: author, theme: theme.avatar)
          .highPriorityGesture(TapGesture().onEnded(openUser), isEnabled: author != .deleted)
      }

      VStack(alignment: .leading, spacing: BadgeView.authorStatsSpacing) {
        if bylineStyle, let openSub, let subName {
          byline(openSub: openSub, subName: subName)
        } else if showsFirstLine {
          if namesYieldWidth {
            Group {
              if userFlair != nil, showAuthorOnPostLinks {
                ViewThatFits(in: .horizontal) {
                  names()
                  names(showsFlair: false)
                }
              } else {
                names()
              }
            }
            .frame(minWidth: 0, idealWidth: namesCanShrink ? 0 : nil, maxWidth: .infinity, alignment: .leading)
          } else {
            names()
          }
        }

        HStack(alignment: .center, spacing: theme.statsText.size * 0.62) {
          if let openSub, let subName, theme.forceSubsAsTags, !showAuthorOnPostLinks {
            Button(action: openSub) {
              Tag(subredditIconKit: nil, text: "r/\(subName)", fontSize: theme.statsText.size, backgroundColor: theme.subColor())
            }
            .buttonStyle(.plain)
          }

          HStack(alignment: .center, spacing: theme.statsText.size * 0.62) {
            if let score {
              let points = score.spokenText
              BadgeStat(icon: likes == false ? "arrow.down" : "arrow.up", text: score.text ?? "", label: likes == nil ? points : "\(points), \(likes == true ? "upvoted" : "downvoted")")
                .foregroundStyle(theme.voteColor(likes, neutral: defaultIconColor))
            }

            if let upvoteRatio {
              let percent = Int((upvoteRatio * 100).rounded())
              BadgeStat(icon: "face.smiling", text: "\(percent)%", label: "\(percent)% upvoted")
            }

            if let commentsCount {
              BadgeStat(icon: "bubble.left", text: commentsCount, label: "\(commentsCount) comments")
            }

            if let newComments = newCommentsCount, newComments > 0 {
              Text("+\(newComments)").foregroundStyle(theme.newCommentsText?.color() ?? Color.accentColor)
                .accessibilityLabel("\(newComments) new")
            }

            BadgeStat(
              icon: "clock",
              text: showAbsoluteTimestamp ? absoluteTimestamp(Int(created)) : timeSince(Int(created)),
              label: showAbsoluteTimestamp ? absoluteTimestamp(Int(created)) : spokenTimeSince(Int(created)),
            )
            .contentShape(Rectangle())
            .highPriorityGesture(TapGesture().onEnded {
              showAbsoluteTimestamp.toggle()
            })

            if saved, !showAvatar, !showsFirstLine {
              Image(systemName: "bookmark.fill").foregroundStyle(.green)
                .accessibilityLabel("Saved")
            }
          }
          .accessibilityElement(children: .combine)
          .accessibilityAction(named: showAbsoluteTimestamp ? "Show relative timestamp" : "Show exact timestamp") {
            showAbsoluteTimestamp.toggle()
          }
        }
        .foregroundStyle(defaultIconColor)
        .contentFont(theme.statsText.size, theme.statsText.weight.t, relativeTo: .meta)
        .if(onTapStats != nil) { view in
          view
            .contentShape(Rectangle())
            .onTapGesture { onTapStats?() }
        }
      }
    }
    .geometryGroup()
    .animation(showAvatar ? nil : spring.delay(0.4), value: saved)
  }
}

private extension BadgeView {
  func names(showsFlair: Bool = true) -> some View {
    HStack(alignment: .center, spacing: 4) {
      if let openSub, let subName {
        Button(action: openSub) {
          if theme.forceSubsAsTags {
            Tag(subredditIconKit: nil, text: "r/\(subName)", fontSize: theme.authorText.size, backgroundColor: theme.subColor())
          } else {
            Text(subName).foregroundStyle(theme.subColor())
              .contentFont(theme.authorText.size, theme.authorText.weight.t, relativeTo: .meta).lineLimit(1)
          }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("r/\(subName)")
        .layoutPriority(1)
      }

      if showAuthorOnPostLinks {
        if openSub != nil, subName != nil {
          Text("·").foregroundStyle(theme.authorText.color().opacity(0.6))
            .accessibilityHidden(true)
        }
        AuthorLink(author: author, color: usernameColor ?? theme.authorText.color(), onOpen: onOpenAuthor)
          .contentFont(theme.authorText.size, openSub != nil && subName != nil ? .regular : theme.authorText.weight.t, relativeTo: .meta)

        if let tag = UserTags.shared.tag(for: author.label) {
          UserTagChip(tag: tag, fontSize: theme.authorText.size)
        }

        if unseen {
          PostLinkGlowDot(unseenType: .dot(commentTheme?.unseenDot ?? ColorSchemes<ThemeColor>(light: .init(hex: "FF0000"), dark: .init(hex: "FF0000"))), seen: false, badge: true).equatable()
        }

        if showsFlair, let userFlair {
          UserFlair(flair: userFlair, flairText: theme.flairText, flairBackground: theme.flairBackground).equatable()
        }
      }

      if saved, !theme.avatar.visible {
        Image(systemName: "bookmark.fill")
          .foregroundStyle(.green)
          .transition(.scale.combined(with: .opacity))
          .accessibilityLabel("Saved")
      }
    }
    .contentFont(theme.authorText.size, relativeTo: .meta)
  }

  func byline(openSub: @escaping () -> Void, subName: String) -> some View {
    let linkColor = theme.newCommentsText?.color() ?? Color.accentColor
    return HStack(alignment: .firstTextBaseline, spacing: 4) {
      Text("in").foregroundStyle(theme.authorText.color())
      Button(action: openSub) {
        Text(subName).fontWeight(.medium).foregroundStyle(linkColor).lineLimit(1)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("r/\(subName)")
      Text("by").foregroundStyle(theme.authorText.color())
      AuthorLink(author: author, color: linkColor, onOpen: onOpenAuthor)
        .fontWeight(.medium)
      if let tag = UserTags.shared.tag(for: author.label) {
        UserTagChip(tag: tag, fontSize: theme.authorText.size)
      }
      if let userFlair {
        UserFlair(flair: userFlair, flairText: theme.flairText, flairBackground: theme.flairBackground).equatable()
      }
      if saved {
        Image(systemName: "bookmark.fill")
          .foregroundStyle(.green)
          .transition(.scale.combined(with: .opacity))
          .accessibilityLabel("Saved")
      }
    }
    .contentFont(theme.authorText.size, relativeTo: .meta)
  }
}

struct AuthorLink: View {
  @Environment(\.nav) private var nav
  @Environment(\.navPlace) private var navPlace
  let author: Author
  let color: Color
  var isOP = false
  var onOpen: (() -> Void)?

  var body: some View {
    Group {
      if let profile = author.profile {
        Button {
          onOpen?()
          nav.to(profile, from: navPlace)
        } label: {
          Text(author.label).foregroundStyle(color)
        }
        .buttonStyle(.plain)
      } else {
        Text(author.label).foregroundStyle(.red)
      }
    }
    .lineLimit(1)
    .accessibilityLabel(isOP ? "u/\(author.label), OP" : "u/\(author.label)")
  }
}

struct BadgeStat: View {
  var icon: String
  var text: String
  var label: String

  var body: some View {
    HStack(alignment: .center, spacing: 3) {
      Image(systemName: icon).imageScale(.small)
      if !text.isEmpty {
        Text(text).contentTransition(.numericText())
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(label)
  }
}

struct Badge: View {
  var post: Post
  var theme: BadgeTheme

  var body: some View {
    if let data = post.data {
      BadgeView(saved: data.saved, author: Author(data.author), userFlair: data.authorFlair, created: data.created, theme: theme, commentsCount: formatBigNumber(data.num_comments), score: data.displayedScore, subName: data.subreddit)
    }
  }
}
