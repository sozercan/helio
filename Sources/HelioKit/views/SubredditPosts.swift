import Defaults
import SwiftUI

struct SubredditPosts: View, Equatable {
  static func == (lhs: SubredditPosts, rhs: SubredditPosts) -> Bool {
    lhs.subreddit == rhs.subreddit
  }

  var subreddit: Subreddit

  @Environment(\.useTheme) private var selectedTheme
  @State private var submitting = false
  @Default(.SubredditFeedDefSettings) private var subFeedSettings

  func caller(_ lastElementId: String?, _ sorting: SubListingSortOption?, _ search: FeedQuery?, _ searchSort: SearchSort, _ context: FeedItemsManager.FetchContext) async -> ([RedditEntityType]?, String?)? {
    guard sorting != nil || !subreddit.feed.isSorted else { return nil }
    if let result = await subreddit.fetchPosts(sort: sorting ?? .best, after: lastElementId, search: search, searchSort: searchSort, contentWidth: context.contentWidth, limit: context.limit, altCredential: context.credential, visibility: context.visibility), let entities = result.0 {
      return (entities, result.1)
    }
    return nil
  }

  static func acceptsPosts(_ subreddit: Subreddit) -> Bool {
    subreddit.feed.community != nil
  }

  var titleFormatted: String {
    switch subreddit.feed {
    case .home: "Home"
    case .forYou: String(localized: "For You")
    case .popular: "Popular"
    case .all: "All"
    case .saved: "Saved"
    case .discover: String(localized: "Discover")
    case let .subreddit(name), let .combined(name): "\(subFeedSettings.showPrefixOnFeedTitle ? "r/" : "")\(subreddit.name ?? name)"
    }
  }

  var body: some View {
    let feed = subreddit.feed
    RedditListingFeed(feedId: subreddit.id, showSubInPosts: feed.isBuiltIn, title: titleFormatted, theme: selectedTheme.postLinks.bg, fetch: caller, initialSorting: feed.isSorted ? subFeedSettings.initialSort(for: feed) : nil, disableSearch: !feed.isSearchable, subreddit: subreddit, hideReadPosts: feed != .saved, hideFilteredSubreddits: feed.isBuiltIn && feed != .saved, hideFilteredContent: feed != .saved, extraActions: Self.acceptsPosts(subreddit) ? [.newPost { submitting = true }] : [], stateOwner: subreddit)
      .sheet(isPresented: $submitting) {
        SubmitPostSheet(subreddit: subreddit.name?.name ?? "")
      }
  }
}
