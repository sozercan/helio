import Defaults
import SwiftUI

struct AttachViewControllerToRouterModifier: ViewModifier {
  var tabID: Nav.TabIdentifier
  @Default(.BehaviorDefSettings) private var behaviorDefSettings

  func body(content: Content) -> some View {
    content
      .background { AttachViewControllerToRouterView(tabID: tabID, disable: !behaviorDefSettings.enableSwipeAnywhere) }
  }
}

extension View {
  func attachViewControllerToRouter(tabID: Nav.TabIdentifier) -> some View {
    self.modifier(AttachViewControllerToRouterModifier(tabID: tabID))
  }

  func injectInTabDestinations(column: Router.Column? = nil) -> some View {
    navigationDestination(for: Router.NavDest.self) { dest in
      RouterDestinationView(dest: dest)
        .if(column != nil && dest.isFeed) {
          $0.environment(\.navColumn, column).columnContentWidth()
        }
    }
  }
}

struct RouterDestinationView: View {
  let dest: Router.NavDest
  var tabID: Nav.TabIdentifier?

  var body: some View {
    Group {
      if case let .web(url) = dest {
        WebPageScreen(url: url)
      } else {
        screen.readableWidth()
      }
    }
    .ignoresPaneHingeInsets()
    .if(tabID != nil) { $0.attachViewControllerToRouter(tabID: tabID!) }
  }

  @ViewBuilder
  private var screen: some View {
    switch dest {
    case let .reddit(reddDest):
      switch reddDest {
      case let .post(post):
        if let sub = post.helioData?.subreddit {
          PostView(post: post, subreddit: sub)
        }
      case let .postHighlighted(post, highlightID):
        if let sub = post.helioData?.subreddit {
          PostView(post: post, subreddit: sub, highlightID: highlightID)
        }
      case let .subFeed(sub):
        SubredditPosts(subreddit: sub)
          .id(dest.subredditFeedName ?? sub.id)
      case let .subInfo(sub):
        SubredditInfo(subreddit: sub)
      case let .multiFeed(multi):
        MultiPostsView(multi: multi)
      case let .multiInfo(multi):
        MultiInfoView(multi: multi)
      case let .user(user):
        UserView(user: user)
      case .friends:
        FriendsView()
      case .modQueue:
        ModQueueView()
      case .recentlyRead:
        RecentlyReadView()
      }
    case let .setting(settingsDest):
      switch settingsDest {
      case .general:
        GeneralPanel()
      case .feeds:
        FeedsPanel()
      case .comments:
        CommentsPanel()
      case .media:
        MediaPanel()
      case .gestures:
        GesturesPanel()
      case .storage:
        StoragePanel()
      case .help:
        HelpPanel()
      case .appearance:
        AppearancePanel()
      case .themeGallery:
        ThemeGalleryPanel()
      case .credentials:
        CredentialsPanel()
      case .about:
        AboutPanel()
      case .commentSwipe:
        CommentSwipePanel()
      case .postSwipe:
        PostSwipePanel()
      case .filteredSubreddits:
        FilteredSubredditsSettings()
      case .faq:
        FAQPanel()
      case .webExtensions:
        WebExtensionsPanel()
      }
    case .web:
      EmptyView()
    }
  }
}

private struct AttachViewControllerToRouterView: UIViewRepresentable {
  var tabID: Nav.TabIdentifier
  var disable: Bool
  func makeUIView(context: Context) -> AttachControllerView {
    let view = AttachControllerView()
    view.nav = context.environment.nav
    view.tabID = tabID
    view.swipeAnywhereEnabled = !disable
    return view
  }

  func updateUIView(_ uiView: AttachControllerView, context: Context) {
    uiView.nav = context.environment.nav
    uiView.tabID = tabID
    uiView.swipeAnywhereEnabled = !disable
    uiView.attachToRouter()
  }
}

private final class AttachControllerView: UIView {
  weak var nav: Nav?
  var tabID: Nav.TabIdentifier = .posts
  var swipeAnywhereEnabled = false

  override func didMoveToWindow() {
    super.didMoveToWindow()
    attachToRouter()
  }

  func attachToRouter() {
    let tabID = tabID
    let swipeAnywhereEnabled = swipeAnywhereEnabled
    Task { @MainActor [weak self] in
      guard let nav = self?.nav else { return }
      if let controller = self?.parentViewController {
        nav[tabID].navController.attach(controller)
      }
      nav[tabID].navController.setSwipeAnywhereEnabled(swipeAnywhereEnabled)
    }
  }
}

private extension UIView {
  var parentViewController: UIViewController? {
    sequence(first: self) {
      $0.next
    }.first(where: { $0 is UIViewController }) as? UIViewController
  }
}
