import Defaults
import HelioCore
import SwiftUI

struct PostLink: View, Equatable {
  static func == (lhs: PostLink, rhs: PostLink) -> Bool {
    lhs.post === rhs.post && lhs.helioData === rhs.helioData && lhs.defSettings == rhs.defSettings && lhs.compact == rhs.compact && lhs.theme == rhs.theme && lhs.contentWidth == rhs.contentWidth && lhs.veil == rhs.veil
  }

  let post: Post
  let helioData: PostHelioData
  var theme: SubPostsListTheme
  var showSub = false
  var secondary = false
  let compact: Bool
  let contentWidth: CGFloat
  var defSettings: PostLinkDefSettings = CachedDefaults[.PostLinkDefSettings]
  var veil: Sensitivity?

  var body: some View {
    if compact {
      PostLinkCompact(
        post: post,
        helioData: helioData,
        theme: theme,
        showSub: showSub,
        secondary: secondary,
        contentWidth: contentWidth,
        defSettings: defSettings,
        veil: veil,
      )
      .equatable()
      .onAppear { rowAppeared(showingMedia: false) }
    } else {
      PostLinkNormal(
        post: post,
        helioData: helioData,
        theme: theme,
        showSub: showSub,
        secondary: secondary,
        contentWidth: contentWidth,
        defSettings: defSettings,
        veil: veil,
      )
      .equatable()
      .onChange(of: ObjectIdentifier(helioData), initial: true) { rowAppeared(showingMedia: veil == nil) }
      .onChange(of: veil) { rowAppeared(showingMedia: veil == nil) }
    }
  }

  private func rowAppeared(showingMedia: Bool) {
    if !secondary {
      helioData.rowAppeared(showingMedia: showingMedia)
    }
  }
}

extension View {
  func readStyle(isRead: Bool, theme: PostLinkTheme) -> some View {
    overlay(PostLinkGlowDot(unseenType: theme.unseenType, seen: isRead, badge: false), alignment: .topTrailing)
      .opacity(theme.unseenType == .fade && isRead ? theme.unseenFadeOpacity : 1)
  }

  func postLinkStyle(post: Post, sub: Subreddit, theme: PostLinkTheme, secondary: Bool, readPostOnScroll: Bool) -> some View {
    self
      .padding(EdgeInsets(top: theme.innerPadding.vertical, leading: theme.innerPadding.horizontal, bottom: theme.innerPadding.vertical, trailing: theme.innerPadding.horizontal))
      .background {
        PostLinkBG(theme: theme, stickied: post.data?.stickied, secondary: secondary)
      }
      .geometryGroup()
      .contentShape(Rectangle())
      .readStyle(isRead: post.isRead, theme: theme)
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
      content.onScrolledPast {
        guard !post.isRead else { return }
        withAnimation { post.markRead() }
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
  @Environment(\.navPlace) private var navPlace
  @Environment(\.nav) private var nav

  var body: some View {
    if isOpenBesideFeed(postID: postID, place: navPlace, in: nav) {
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
func isOpenBesideFeed(postID: String, place: NavPlace, in nav: Nav) -> Bool {
  guard place.column == .feed else { return false }
  let router = nav[place.tab]
  if router.pairedTab != nil {
    return router.tabSelection?.route.post?.id.bareID == postID
  }
  return place.tab == .posts && router.showsPostBesideFeed && router.postColumn.first?.route.post?.id.bareID == postID
}
