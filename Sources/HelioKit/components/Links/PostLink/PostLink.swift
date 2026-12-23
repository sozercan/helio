import Defaults
import NukeUI
import SwiftUI

struct PostLink: View, Equatable, Identifiable {
  static func == (lhs: PostLink, rhs: PostLink) -> Bool {
    lhs.post === rhs.post && lhs.sub === rhs.sub && lhs.helioData === rhs.helioData && lhs.repostAvatarRequest?.url == rhs.repostAvatarRequest?.url && lhs.defSettings == rhs.defSettings && lhs.compactPerSubreddit == rhs.compactPerSubreddit && lhs.theme == rhs.theme && lhs.contentWidth == rhs.contentWidth && lhs.veil == rhs.veil
  }

  let post: Post
  let sub: Subreddit
  let helioData: PostHelioData
  weak var controller: UIViewController?
  var repostAvatarRequest: ImageRequest?
  var theme: SubPostsListTheme
  var showSub = false
  var secondary = false
  let compactPerSubreddit: Bool?
  let contentWidth: CGFloat
  var defSettings: PostLinkDefSettings = CachedDefaults[.PostLinkDefSettings]
  var veil: Sensitivity?

  var id: String {
    post.id
  }

  var body: some View {
    if compactPerSubreddit ?? defSettings.compactMode.enabled {
      PostLinkCompact(
        post: post,
        sub: sub,
        helioData: helioData,
        controller: controller,
        theme: theme,
        showSub: showSub,
        secondary: secondary,
        contentWidth: contentWidth,
        defSettings: defSettings,
        veil: veil,
      )
      .equatable()
    } else {
      PostLinkNormal(
        post: post,
        sub: sub,
        helioData: helioData,
        controller: controller,
        theme: theme,
        showSub: showSub,
        secondary: secondary,
        contentWidth: contentWidth,
        defSettings: defSettings,
        veil: veil,
      )
      .equatable()
    }
  }
}

extension View {
  func postLinkStyle(post: Post, sub: Subreddit, theme: PostLinkTheme, secondary: Bool, readPostOnScroll: Bool) -> some View {
    let seen = (post.data?.helioSeen ?? false)
    let fadeReadPosts = theme.unseenType == .fade
    return self
      .padding(EdgeInsets(top: theme.innerPadding.vertical, leading: theme.innerPadding.horizontal, bottom: theme.innerPadding.vertical, trailing: theme.innerPadding.horizontal))
      .background {
        PostLinkBG(theme: theme, stickied: post.data?.stickied, secondary: secondary)
      }
      .overlay(PostLinkGlowDot(unseenType: theme.unseenType, seen: seen, badge: false), alignment: .topTrailing)
      .geometryGroup()
      .task(id: ObjectIdentifier(post)) { post.joinVoteSync() }
      .contentShape(Rectangle())
      .opacity(fadeReadPosts && seen ? theme.unseenFadeOpacity : 1)
      .overlay {
        if !secondary {
          OpenPostHighlight(postID: post.id, cornerRadius: theme.cornerRadius)
        }
      }
      .contextMenu(menuItems: {
        PostLinkContext(post: post)

        if let permalink = post.data?.permalink {
          Button {
            ShareUtils.shareItem(item: "https://reddit.com\(permalink.escape.urlEncoded)")
          } label: { Label("Share", systemImage: "square.and.arrow.up") }
        }

      }, preview: { PostLinkContextPreview(post: post, sub: sub) })
      .foregroundStyle(.primary)
      .multilineTextAlignment(.leading)
      .modifier(ReadOnScrollModifier(post: post, enabled: readPostOnScroll))
  }
}

struct ReadOnScrollModifier: ViewModifier {
  var post: Post
  var enabled: Bool

  func body(content: Content) -> some View {
    if enabled {
      content.onGeometryChange(for: Bool.self) { $0.frame(in: .global).maxY <= 0 } action: { scrolledPast in
        guard scrolledPast, !(post.data?.helioSeen ?? false) else { return }
        let visitContext = Post.SeenVisitContext.current()
        Task(priority: .background) { await post.toggleSeen(true, optimistic: true, visitContext: visitContext) }
      }
    } else {
      content
    }
  }
}

struct PostLinkGlowDot: View, Equatable {
  static func == (lhs: PostLinkGlowDot, rhs: PostLinkGlowDot) -> Bool {
    lhs.unseenType == rhs.unseenType && lhs.seen == rhs.seen
  }

  let unseenType: UnseenType
  let seen: Bool
  let badge: Bool

  var body: some View {
    ZStack {
      switch unseenType {
      case let .dot(color):
        ZStack {
          Circle()
            .fill(badge ? color() : Color.hex("CFFFDE"))
            .frame(width: 5, height: 5)
          Circle()
            .fill(color())
            .frame(width: 8, height: 8)
            .blur(radius: 8)
        }
      case .fade:
        EmptyView()
      }
    }
    .padding(badge ? .horizontal : .all, badge ? 6 : 11)
    .scaleEffect(seen ? 0.1 : 1)
    .opacity(seen ? 0 : 1)
    .allowsHitTesting(false)
  }
}

struct OpenPostHighlight: View {
  let postID: String
  let cornerRadius: CGFloat
  var outline = false
  @Environment(\.navColumn) private var navColumn
  @Environment(\.nav) private var nav

  var body: some View {
    if isOpenBesideFeed(postID: postID, column: navColumn, in: nav) {
      let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
      Group {
        if outline {
          shape.strokeBorder(Color.accentColor, lineWidth: 3)
        } else {
          shape.fill(Color.accentColor.opacity(0.12))
            .overlay(alignment: .leading) {
              Rectangle().fill(Color.accentColor).frame(width: 3)
            }
        }
      }
      .allowsHitTesting(false)
    }
  }
}

struct PostLinkBG: View, Equatable {
  let theme: PostLinkTheme
  let stickied: Bool?
  let secondary: Bool
  var body: some View {
    ZStack {
      if !secondary, theme.outerHPadding == 0 {
        theme.bg.color()
        if stickied ?? false {
          theme.stickyPostBorderColor.color()
        }
      } else {
        if theme.bg.blurry {
          RR(theme.cornerRadius, .ultraThinMaterial)
        }

        RoundedRectangle(cornerRadius: theme.cornerRadius, style: .continuous).fill(secondary ? .primary.opacity(0.06) : theme.bg.color())

        if stickied ?? false {
          RoundedRectangle(cornerRadius: theme.cornerRadius, style: .continuous)
            .stroke(theme.stickyPostBorderColor.color(), lineWidth: theme.stickyPostBorderColor.thickness)
        }
      }
    }
    .allowsHitTesting(false)
    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius, style: .continuous))
  }
}

@MainActor
func isOpenBesideFeed(postID: String, column: Router.Column?, in nav: Nav) -> Bool {
  column == .feed && nav[.posts].showsPostBesideFeed && nav[.posts].postColumn.first?.id == postID
}
