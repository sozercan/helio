import SwiftUI

struct SubredditMyPostsTab: View {
  var subreddit: Subreddit

  private enum LoadState {
    case loading, loaded([Post]), failed, signedOut
  }

  @State private var state = LoadState.loading
  @Environment(\.screenAccount) private var account
  @Environment(\.windowMetrics) private var windowMetrics

  private struct LoadKey: Hashable {
    let feed: Feed
    let account: ScreenAccount?
  }

  private var loadKey: LoadKey {
    LoadKey(feed: subreddit.feed, account: account)
  }

  var body: some View {
    Group {
      Color.clear
        .frame(height: 0)
        .accessibilityHidden(true)
        .task(id: loadKey) { await load() }
      switch state {
      case .loading:
        ProgressView()
          .frame(maxWidth: .infinity, minHeight: 200)
      case let .loaded(posts) where posts.isEmpty:
        Text("You haven't posted here recently")
          .foregroundStyle(Color.secondaryText)
          .frame(maxWidth: .infinity, minHeight: 200)
      case let .loaded(posts):
        ForEach(posts) { post in
          ShortPostLink(noHPad: false, post: post)
        }
      case .failed:
        VStack(spacing: 12) {
          Text("Couldn't load your posts")
            .foregroundStyle(Color.secondaryText)
          Button("Try again", systemImage: "arrow.clockwise") {
            Task { await load() }
          }
          .buttonStyle(.actionSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: 200)
      case .signedOut:
        Text("Sign in to see your posts")
          .foregroundStyle(Color.secondaryText)
          .frame(maxWidth: .infinity, minHeight: 200)
      }
    }
    .listRowBackground(Color.clear)
    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
  }

  private func load() async {
    guard let credential = account?.credential, let userName = credential.userName else {
      state = .signedOut
      return
    }
    state = .loading
    let search = RedditAPI.AdvancedPostsSearch(query: FeedQuery(text: "author:\(userName)"), sort: .new, limit: 25)
    let result = await RedditAPI.shared.searchInSubreddit(subreddit.feed, search, account: credential)
    guard !Task.isCancelled, ScreenAccount.selected?.id == credential.id else { return }
    guard case let .success(page) = result else {
      withAnimation { state = .failed }
      return
    }
    let datas = page.items.compactMap { item in
      if case let .first(data) = item {
        data
      } else {
        nil
      }
    }
    let subreddit = subreddit
    let surface = PostSurface(window: windowMetrics)
    let posts = await Task.detached(priority: .userInitiated) {
      Post.initMultiple(datas: datas, account: credential.authorizationID, sub: subreddit, surface: surface, fetchLinkMetadata: false)
    }.value
    guard !Task.isCancelled else { return }
    withAnimation { state = .loaded(posts) }
  }
}
