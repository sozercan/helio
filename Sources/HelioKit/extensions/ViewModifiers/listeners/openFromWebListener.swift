import SwiftUI

extension View {
  func openFromWebListener() -> some View {
    modifier(OpenFromWebListener())
  }
}

private struct OpenFromWebListener: ViewModifier {
  @Environment(\.nav) private var nav

  private func routeParsed(_ parsed: RedditURLType, originalURL: URL, reset: Bool) {
    withAnimation {
      switch parsed {
      case let .post(postID, subID):
        nav.navigateTo(.posts, .reddit(.post(Post(id: postID, subID: subID))), reset)
      case let .comment(commentID, postID, subID):
        nav.navigateTo(.posts, .reddit(.postHighlighted(Post(id: postID, subID: subID), commentID)), reset)
      case let .subreddit(name):
        nav.navigateTo(.posts, .reddit(.subFeed(Subreddit(id: name))), reset)
      case let .user(username):
        nav.navigateTo(.posts, .reddit(.user(User(id: username))), reset)
      case let .shareLink(shareURL):
        Task {
          if let resolved = await RedditShareLinkResolver.shared.resolve(shareURL) {
            let resolvedParsed = parseRedditURL(resolved.absoluteString)
            await MainActor.run {
              if case .shareLink = resolvedParsed {
                nav.openURL(shareURL)
              } else {
                routeParsed(resolvedParsed, originalURL: resolved, reset: reset)
              }
            }
          } else {
            await MainActor.run {
              nav.openURL(shareURL)
            }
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
            nav.openURL(safariURL)
          }
        }
      }
    }
  }

  func body(content: Content) -> some View {
    content
      .onOpenURL { url in
        let parsed = parseRedditURL(url.absoluteString)
        let reset = nav.activeTab != .posts
        routeParsed(parsed, originalURL: url, reset: reset)
      }
  }
}
