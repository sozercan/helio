import SwiftUI

extension View {
  func openFromWebListener() -> some View {
    modifier(OpenFromWebListener())
  }
}

private struct OpenFromWebListener: ViewModifier {
  @Environment(\.nav) private var nav

  private func routeParsed(_ parsed: RedditURLType, originalURL: URL) {
    let reset = nav.activeTab != .posts
    withAnimation {
      switch parsed {
      case let .post(postID, subreddit):
        nav.navigateTo(.posts, NavEntry(.post(PostRef(postID: postID, subreddit: subreddit))), reset)
      case let .comment(commentID, postID, subreddit):
        nav.navigateTo(.posts, NavEntry(.post(PostRef(postID: postID, subreddit: subreddit, comment: ThingID(.comment, commentID)))), reset)
      case let .subreddit(name):
        nav.openIncomingFeed(named: name)
      case let .user(username):
        nav.navigateTo(.posts, .user(User(name: username)), reset)
      case let .shareLink(shareURL):
        nav.resolveShareLink(shareURL, from: nav.frontPlace) { resolved in
          let resolvedParsed = parseRedditURL(resolved.absoluteString)
          if case .shareLink = resolvedParsed {
            nav.openWebFallback(shareURL, from: nav.frontPlace, source: .incoming)
          } else {
            routeParsed(resolvedParsed, originalURL: resolved)
          }
        }
      default:
        let urlStringWithoutScheme = originalURL.absoluteString.replacingOccurrences(of: "helioapp://", with: "")
        let targetString = urlStringWithoutScheme.hasPrefix("http://") || urlStringWithoutScheme.hasPrefix("https://")
          ? urlStringWithoutScheme
          : "https://" + urlStringWithoutScheme
        if let safariURL = URL(string: targetString) {
          if isImageUrl(safariURL.absoluteString) {
            let imageView = ImageView(url: safariURL)
            let hostingController = UIHostingController(rootView: imageView)
            hostingController.overrideUserInterfaceStyle = .dark
            (nav.window ?? UIApplication.shared.firstKeyWindow)?.rootViewController?.present(hostingController, animated: true)
          } else {
            nav.openWebFallback(safariURL, from: nav.frontPlace, source: .incoming)
          }
        }
      }
    }
  }

  func body(content: Content) -> some View {
    content
      .onOpenURLWhenUnlocked { url in
        nav.cancelPendingShareLinkResolution()
        let parsed = parseRedditURL(url.absoluteString)
        routeParsed(parsed, originalURL: url)
      }
      .onDisappear {
        nav.cancelPendingShareLinkResolution()
      }
  }
}
