import Defaults
import MarkdownUI
import SwiftUI

struct SubredditWikiTab: View {
  var subreddit: Subreddit

  private enum LoadState {
    case loading, loaded(String), unavailable, failed
  }

  private struct LoadKey: Hashable {
    var subredditID: String
    var credentialID: UUID?
    var authorization: RedditCredential.AuthorizationID?
  }

  @State private var state = LoadState.loading
  @Default(.GeneralDefSettings) private var generalDefSettings

  private var credential: RedditCredential? {
    RedditCredentialsManager.shared.selectedCredential(id: generalDefSettings.redditCredentialSelectedID)
  }

  @Environment(\.contentTypeSize) private var dynamicTypeSize

  var body: some View {
    Group {
      Color.clear
        .frame(height: 0)
        .accessibilityHidden(true)
        .task(id: LoadKey(subredditID: subreddit.id, credentialID: credential?.id, authorization: credential?.authorizationID)) { await load() }
      switch state {
      case .loading:
        ProgressView()
          .frame(maxWidth: .infinity, minHeight: 200)
      case let .loaded(markdown):
        Markdown(markdown, baseURL: Self.baseURL(for: subreddit.rawSubredditName))
          .markdownTheme(.helioMarkdown(fontSize: ContentTextScale.size(16, dynamicTypeSize: dynamicTypeSize), textSelection: true))
          .markdownImageProvider(.helio)
          .opensLinksInItsColumn()
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 16)
      case .unavailable:
        Text("This subreddit doesn't have a public wiki")
          .foregroundStyle(Color.secondaryText)
          .frame(maxWidth: .infinity, minHeight: 200)
      case .failed:
        VStack(spacing: 12) {
          Text("Couldn't load the wiki")
            .foregroundStyle(Color.secondaryText)
          Button("Try again", systemImage: "arrow.clockwise") {
            Task { await load() }
          }
          .buttonStyle(.actionSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: 200)
      }
    }
    .listRowBackground(Color.clear)
    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
  }

  static func baseURL(for subreddit: String) -> URL? {
    URL(string: "https://www.reddit.com/r/\(subreddit)/wiki/")
  }

  private func load() async {
    state = .loading
    let name = subreddit.rawSubredditName
    let credential = credential
    let result = await RedditAPI.shared.fetchWikiPage(name, altCredential: credential)
    guard !Task.isCancelled, name == subreddit.rawSubredditName, credential?.id == self.credential?.id, credential?.authorizationID == self.credential?.authorizationID else { return }
    withAnimation {
      switch result {
      case let .page(markdown): state = .loaded(markdown)
      case .unavailable: state = .unavailable
      case .failed: state = .failed
      }
    }
  }
}
