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
    let inline = rewriting(markdown, pattern: #"(!?)\[([^\]]*)\]\(\s*([^)\s]+)(\s+(?:"[^"]*"|'[^']*'))?\s*\)"#) { groups in
      guard groups[1].isEmpty else { return nil }
      return "[\(groups[2])](\(absoluteWikiURL(groups[3], subreddit: subreddit))\(groups[4]))"
    }
    var definitions: [String: String] = [:]
    let withoutDefinitions = rewriting(inline, pattern: #"(?m)^ {0,3}\[([^\]]+)\]:[ \t]*(\S+)[^\n]*\n?"#) { groups in
      definitions[groups[1].lowercased()] = absoluteWikiURL(groups[2], subreddit: subreddit)
      return ""
    }
    guard !definitions.isEmpty else { return withoutDefinitions }
    return rewriting(withoutDefinitions, pattern: #"(!?)\[([^\]]+)\]\[([^\]]*)\]"#) { groups in
      let label = (groups[3].isEmpty ? groups[2] : groups[3]).lowercased()
      guard let url = definitions[label] else { return nil }
      return "\(groups[1])[\(groups[2])](\(url))"
    }
  }

  private static func rewriting(_ text: String, pattern: String, replace: ([String]) -> String?) -> String {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
    let source = text as NSString
    var result = ""
    var cursor = 0
    for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
      let groups = (0 ..< match.numberOfRanges).map { index in
        match.range(at: index).location == NSNotFound ? "" : source.substring(with: match.range(at: index))
      }
      result += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
      result += replace(groups) ?? groups[0]
      cursor = match.range.location + match.range.length
    }
    return result + source.substring(from: cursor)
  }

  static func absoluteWikiURL(_ target: String, subreddit: String) -> String {
    let lowered = target.lowercased()
    if lowered.hasPrefix("http://") || lowered.hasPrefix("https://") || lowered.hasPrefix("mailto:") || target.hasPrefix("#") || target.contains("|") {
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
