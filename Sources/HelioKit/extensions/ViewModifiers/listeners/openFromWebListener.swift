import SwiftUI

extension View {
  func openFromWebListener() -> some View {
    modifier(OpenFromWebListener())
  }
}

private struct OpenFromWebListener: ViewModifier {
  @Environment(\.nav) private var nav

  func body(content: Content) -> some View {
    content
      .onOpenURL { url in
        let parsed = parseRedditURL(url.absoluteString)
        let reset = nav.activeTab != .posts
        withAnimation {
          switch parsed {
          case let .post(postID, subID):
            nav.navigateTo(.posts, .reddit(.post(Post(id: postID, subID: subID))), reset)
          case let .subreddit(name):
            nav.navigateTo(.posts, .reddit(.subFeed(Subreddit(id: name))), reset)
          case let .user(username):
            nav.navigateTo(.posts, .reddit(.user(User(id: username))), reset)
          default:
            let urlStringWithoutScheme = url.absoluteString.replacingOccurrences(of: "helioapp://", with: "")

            if let safariURL = URL(string: "https://" + urlStringWithoutScheme) {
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
  }
}
