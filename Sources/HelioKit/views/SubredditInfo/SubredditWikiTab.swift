import MarkdownUI
import SwiftUI

struct SubredditWikiTab: View {
  var subreddit: Subreddit

  private enum LoadState {
    case loading, loaded(String), unavailable
  }

  @State private var state = LoadState.loading

  var body: some View {
    Group {
      Color.clear
        .frame(height: 0)
        .accessibilityHidden(true)
        .task(id: subreddit.id) { await load() }
      switch state {
      case .loading:
        ProgressView()
          .frame(maxWidth: .infinity, minHeight: 200)
      case let .loaded(markdown):
        Markdown(MarkdownUtil.markdownContent(markdown))
          .markdownTheme(.helioMarkdown(fontSize: 16, textSelection: true))
          .markdownImageProvider(.helio)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 16)
      case .unavailable:
        Text("This subreddit doesn't have a public wiki")
          .foregroundStyle(Color.secondaryText)
          .frame(maxWidth: .infinity, minHeight: 200)
      }
    }
    .listRowBackground(Color.clear)
    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
  }

  private func load() async {
    state = .loading
    let name = subreddit.rawSubredditName
    guard let markdown = await RedditAPI.shared.fetchWikiPage(name), !markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      withAnimation { state = .unavailable }
      return
    }
    withAnimation { state = .loaded(markdown) }
  }
}
