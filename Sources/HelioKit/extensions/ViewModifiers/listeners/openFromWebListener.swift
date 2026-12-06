import SwiftUI

extension View {
  func openFromWebListener() -> some View {
    modifier(OpenFromWebListener())
  }
}

private struct OpenFromWebListener: ViewModifier {
  @Environment(\.nav) private var nav
  @State private var shareResolutionTask: Task<Void, Never>?
  @State private var openGeneration: UInt64 = 0

  private func routeParsed(_ parsed: RedditURLType, originalURL: URL, generation: UInt64) {
    let reset = nav.activeTab != .posts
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
        shareResolutionTask?.cancel()
        shareResolutionTask = Task {
          let resolved = await RedditShareLinkResolver.shared.resolve(shareURL)
          guard !Task.isCancelled else { return }
          await MainActor.run {
            guard openGeneration == generation else { return }
            if let resolved {
              let resolvedParsed = parseRedditURL(resolved.absoluteString)
              if case .shareLink = resolvedParsed {
                nav.openURL(shareURL)
              } else {
                routeParsed(resolvedParsed, originalURL: resolved, generation: generation)
              }
            } else {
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
        shareResolutionTask?.cancel()
        openGeneration &+= 1
        let generation = openGeneration
        let parsed = parseRedditURL(url.absoluteString)
        routeParsed(parsed, originalURL: url, generation: generation)
      }
      .onDisappear {
        shareResolutionTask?.cancel()
      }
  }
}
