import SwiftUI

struct SubredditMyPostsTab: View {
  var subreddit: Subreddit

  private enum LoadState {
    case loading, loaded([Post]), failed, signedOut
  }

  @State private var state = LoadState.loading
  @Environment(\.screenAccount) private var account

  private struct LoadKey: Hashable {
    let subredditID: String
    let account: ScreenAccount?
  }

  private var loadKey: LoadKey {
    LoadKey(subredditID: subreddit.id, account: account)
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
    let name = subreddit.data?.display_name ?? subreddit.id
    state = .loading
    let search = RedditAPI.AdvancedPostsSearch(subreddit: name, flairs: nil, searchQuery: "author:\(userName)", sortOption: .new, limit: 25)
    let result = await RedditAPI.shared.searchInSubreddit(name, search, account: credential)
    guard !Task.isCancelled, ScreenAccount.selected?.id == credential.id else { return }
    guard let (children, _) = result, let children else {
      withAnimation { state = .failed }
      return
    }
    let posts = children.compactMap { child -> Post? in
      guard case let .first(data) = child.data else { return nil }
      return Post(data: data, sub: subreddit, fetchLinkMetadata: false)
    }
    withAnimation { state = .loaded(posts) }
  }
}
