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

  func injectInTabDestinations(_ place: NavPlace, measuresWidth: Bool = false) -> some View {
    navigationDestination(for: NavEntry.self) { dest in
      RouterDestinationView(dest: dest, place: place)
        .if(measuresWidth) { $0.columnContentWidth() }
    }
  }
}

struct RouterDestinationView: View {
  let dest: NavEntry
  let place: NavPlace
  var tabID: Nav.TabIdentifier?
  @Environment(\.screenStack) private var stack
  @State private var ownStack = OwnStack()

  private final class OwnStack {}

  var body: some View {
    let state = dest.state(in: stack ?? ownStack)
    Group {
      if case let .web(url) = dest.route {
        WebPageScreen(url: url, state: state)
      } else {
        screen(state).readableWidth()
      }
    }
    .environment(\.navPlace, place)
    .ignoresPaneHingeInsets()
    .if(tabID != nil) { $0.attachViewControllerToRouter(tabID: tabID!) }
  }

  @ViewBuilder
  private func screen(_ state: ScreenState) -> some View {
    switch dest.route {
    case let .post(ref):
      let post = dest.post(ref)
      PostView(post: post, subreddit: post.subreddit, highlightID: ref.comment, state: state)
    case let .feed(feed):
      SubredditPosts(subreddit: dest.subreddit(feed), state: state)
        .id(feed.rowID)
    case let .subredditInfo(feed):
      SubredditInfo(subreddit: dest.subreddit(feed), state: state)
    case let .multi(path):
      MultiPostsView(multi: dest.multi(path), state: state)
        .id(path.rowID)
    case let .multiInfo(path):
      MultiInfoView(multi: dest.multi(path), state: state)
    case let .user(name):
      UserView(user: dest.user(name), state: state)
    case .friends:
      FriendsView()
    case .modQueue:
      ModQueueView(state: state)
    case .recentlyRead:
      RecentlyReadView()
    case let .setting(setting):
      SettingsPanel(setting: setting)
    case .web:
      EmptyView()
    }
  }
}

private struct SettingsPanel: View {
  let setting: Route.Setting

  var body: some View {
    switch setting {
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
