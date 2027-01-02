import Defaults
import SwiftUI

extension EnvironmentValues {
  @Entry var duoShowsSource = false
  @Entry var duoShowsMedia = false
  @Entry var discussionState: ScreenState?
}

struct DuoPostMenu: View {
  let post: Post
  let state: ScreenState
  @Environment(\.nav) private var nav
  @Environment(\.commandTargets) private var commands
  @Environment(\.duoExpand) private var expand
  @Environment(\.duoSwap) private var swap
  @Environment(\.duoSource) private var source
  @Environment(\.lightBoxPresenter) private var presenter
  @Environment(\.screenAccount) private var account
  @Default(.PostPageDefSettings) private var settings
  @Default(.PostLinkDefSettings) private var links
  @Default(.SubredditFeedDefSettings) private var feeds

  private func read(_ entry: NavEntry) {
    if source?.wrappedValue != nil {
      source?.wrappedValue = nil
      return
    }
    if let data = post.data, let presenter,
       feeds.veil(for: data, blurNSFW: settings.blurNSFW, blurSpoilers: links.blurNSFW) == nil
    {
      let media = LightBoxMedia.of(post.helioData?.extractedMediaForcedNormal)
      if !media.isEmpty {
        let pages = LightBoxPost(key: post.id, title: data.title, badgeKit: data.badgeKit, avatarImageRequest: post.helioData?.avatarImageRequest, entity: post).pages(media)
        presenter.timeline = LightBoxTimeline(pages: pages, start: 0, place: .posts(.post), account: account, discussionState: state, showsDiscussion: true)
        return
      }
    }
    source?.wrappedValue = entry
  }

  var body: some View {
    @Bindable var router = nav[.posts]
    Menu {
      if let source, let entry = router.postColumn.first {
        Button(source.wrappedValue == nil ? "Post and Comments" : "Show Feed", systemImage: "rectangle.split.2x1") { read(entry) }
        Toggle("Pin Post", systemImage: "pin", isOn: $router.pinsPost)
        if source.wrappedValue == nil, let reveal = commands.revealAction(for: post) {
          Button("Find Post in Feed", systemImage: "scope", action: reveal)
        }
      }
      if let swap {
        Button("Swap Sides", systemImage: "arrow.left.arrow.right") { swap.wrappedValue.toggle() }
      }
      if let expand {
        Button(source == nil ? "Restore Panes" : "Expand Post", systemImage: source == nil ? "rectangle.split.2x1" : "arrow.up.left.and.arrow.down.right") { expand.wrappedValue = source == nil ? nil : .post }
      }
      Button("Close Post", systemImage: "xmark") { router.closePost() }
    } label: {
      Label("Post Panes", systemImage: router.pinsPost ? "pin.fill" : "rectangle.split.2x1")
    }
  }
}

struct DuoSourcePane: View {
  let post: Post
  let state: ScreenState
  let dismiss: () -> Void
  @Environment(\.useTheme) private var theme
  @Default(.BehaviorDefSettings) private var behavior
  @Default(.PostPageDefSettings) private var settings
  @Default(.PostLinkDefSettings) private var links
  @Default(.SubredditFeedDefSettings) private var feeds

  private var article: URL? {
    guard !behavior.openLinksInDefaultBrowser, let data = post.data,
          feeds.veil(for: data, blurNSFW: settings.blurNSFW, blurSpoilers: links.blurNSFW) == nil,
          case let .link(model) = post.helioData?.extractedMediaForcedNormal?.shown,
          let url = model.previewURL, ["http", "https"].contains(url.scheme?.lowercased()) else { return nil }
    return url
  }

  var body: some View {
    Group {
      if let article {
        WebPageScreen(url: article, state: state)
      } else if let data = post.helioData {
        List {
          PostContent(post: post, helioData: data, recordReadHistory: false, showsScore: settings.floatingActions, presentation: state.postPresentation)
            .listRowBackground(Color.clear).listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .themedListBG(theme.posts.bg)
      }
    }
    .ignoresPaneHingeInsets()
    .navigationBarBackButtonHidden()
    .environment(\.discussionState, state)
    .toolbar {
      ToolbarItem(placement: .topBarLeading) {
        Button("Show Feed", systemImage: "chevron.backward", action: dismiss)
      }
    }
    .environment(\.navPlace, .posts(.post))
    .columnContentWidth()
  }
}
