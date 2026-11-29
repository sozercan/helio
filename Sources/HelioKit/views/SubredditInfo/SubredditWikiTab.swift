import MarkdownUI
import SwiftUI

struct SubredditWikiTab: View {
  var subreddit: Subreddit

  private enum LoadState {
    case loading, loaded(String), unavailable, failed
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
        Markdown(MarkdownUtil.markdownContent(Self.absolutizingLinks(in: markdown, subreddit: subreddit.rawSubredditName)))
          .markdownTheme(.helioMarkdown(fontSize: 16, textSelection: true))
          .markdownImageProvider(.helio)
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

  static func absolutizingLinks(in markdown: String, subreddit: String) -> String {
    guard let regex = try? NSRegularExpression(pattern: #"\]\(([^)\s]+)\)"#) else { return markdown }
    let source = markdown as NSString
    var result = ""
    var cursor = 0
    for match in regex.matches(in: markdown, range: NSRange(location: 0, length: source.length)) {
      let target = source.substring(with: match.range(at: 1))
      result += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
      result += "](\(absoluteWikiURL(target, subreddit: subreddit)))"
      cursor = match.range.location + match.range.length
    }
    return result + source.substring(from: cursor)
  }

  static func absoluteWikiURL(_ target: String, subreddit: String) -> String {
    let lowered = target.lowercased()
    if lowered.hasPrefix("http://") || lowered.hasPrefix("https://") || lowered.hasPrefix("mailto:") || target.hasPrefix("#") {
      return target
    }
    if target.hasPrefix("/") {
      return "https://www.reddit.com\(target)"
    }
    return "https://www.reddit.com/r/\(subreddit)/wiki/\(target)"
  }

  private func load() async {
    state = .loading
    let name = subreddit.rawSubredditName
    let result = await RedditAPI.shared.fetchWikiPage(name)
    withAnimation {
      switch result {
      case let .page(markdown): state = .loaded(markdown)
      case .unavailable: state = .unavailable
      case .failed: state = .failed
      }
    }
  }
}
