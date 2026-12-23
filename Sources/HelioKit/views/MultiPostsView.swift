import Defaults
import SwiftUI

struct MultiPostsView: View {
  var multi: Multi
  let state: ScreenState

  @Environment(\.useTheme) private var selectedTheme
  @Default(.SubredditFeedDefSettings) var subFeedSettings

  func caller(_ lastElementId: String?, _ sorting: SubListingSortOption?, _ search: FeedQuery?, _ searchSort: SearchSort, _ context: FeedItemsManager.FetchContext) async -> PageResult<RedditEntityType> {
    await multi.fetchPosts(sort: sorting ?? .best, after: lastElementId, contentWidth: context.contentWidth, limit: context.limit, account: context.credential, visibility: context.visibility)
  }

  var body: some View {
    RedditListingFeed(feedId: multi.id, showSubInPosts: true, title: "\(subFeedSettings.showPrefixOnFeedTitle ? "m/" : "")\(multi.data?.name ?? "Multi")", theme: selectedTheme.postLinks.bg, fetch: caller, initialSorting: subFeedSettings.preferredSort, disableSearch: true, sessionFeedName: ReadingSessionStore.feedIdentifier(for: .multi(multi)), hideReadPosts: true, hideFilteredSubreddits: true, hideFilteredContent: true, state: state)
  }
}
