import Defaults
import SwiftUI

struct SubredditPosts: View, Equatable {
  static func == (lhs: SubredditPosts, rhs: SubredditPosts) -> Bool {
    lhs.subreddit == rhs.subreddit
  }

  var subreddit: Subreddit
  let state: ScreenState

  @Environment(\.useTheme) private var selectedTheme
  @State private var submitting = false
  @Environment(\.screenAccount) private var account
  @Default(.SubredditFeedDefSettings) private var subFeedSettings

  private static func fetcher(for subreddit: Subreddit) -> FeedItemsManager.ItemsFetchFn {
    { after, sorting, search, searchSort, context in
      let sort = sorting ?? .best
      let prefetched = context.opensFeed && search == nil ? FeedPrefetch.shared.take(.init(account: context.credential.authorizationID, feed: subreddit.feed, sort: sort, limit: context.limit, showAll: Defaults[.SubredditFeedDefSettings].showsHidden(in: subreddit.feed))) : nil
      return await subreddit.fetchPosts(sort: sort, after: after, search: search, searchSort: searchSort, surface: context.surface, limit: context.limit, account: context.credential, visibility: context.visibility, prefetched: prefetched)
    }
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
    RedditListingFeed(showSubInPosts: feed.isBuiltIn, title: titleFormatted, theme: selectedTheme.postLinks.bg, fetch: Self.fetcher(for: subreddit), initialSorting: feed.isSorted ? subFeedSettings.initialSort(for: feed) : nil, disableSearch: !feed.isSearchable, subreddit: subreddit, hideReadPosts: feed != .saved, hideFilteredSubreddits: feed.isBuiltIn && feed != .saved, hideFilteredContent: feed != .saved, extraActions: Self.acceptsPosts(subreddit) ? [.newPost { submitting = true }] : [], state: state)
      .sheet(isPresented: $submitting) {
        SubmitPostSheet(subreddit: subreddit.name?.name ?? "", account: account)
      }
  }
}
