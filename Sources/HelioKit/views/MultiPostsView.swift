import Defaults
import SwiftUI

struct MultiPostsView: View {
  var multi: Multi
  let state: ScreenState

  @Environment(\.useTheme) private var selectedTheme
  @Default(.SubredditFeedDefSettings) var subFeedSettings

  private static func fetcher(for multi: Multi) -> FeedItemsManager.ItemsFetchFn {
    { after, sorting, _, _, context in
      await multi.fetchPosts(sort: sorting ?? .best, after: after, contentWidth: context.contentWidth, limit: context.limit, account: context.credential, visibility: context.visibility)
    }
  }

  var body: some View {
    RedditListingFeed(feedId: multi.id, showSubInPosts: true, title: "\(subFeedSettings.showPrefixOnFeedTitle ? "m/" : "")\(multi.data?.name ?? "Multi")", theme: selectedTheme.postLinks.bg, fetch: Self.fetcher(for: multi), initialSorting: subFeedSettings.preferredSort, disableSearch: true, sessionFeedName: ReadingSessionStore.feedIdentifier(for: .multi(multi)), hideReadPosts: true, hideFilteredSubreddits: true, hideFilteredContent: true, state: state)
  }
}
