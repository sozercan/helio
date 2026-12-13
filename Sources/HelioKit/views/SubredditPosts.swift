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

  func caller(_ lastElementId: String?, _ sorting: SubListingSortOption?, _ searchQuery: String?, _ flair: String?, _ context: FeedItemsManager<SubListingSortOption>.FetchContext) async -> ([RedditEntityType]?, String?)? {
    guard sorting != nil || subreddit.id == forYouKeyword else { return nil }
    if let result = await subreddit.fetchPosts(sort: sorting ?? .best, after: lastElementId, searchText: searchQuery, contentWidth: context.contentWidth, flair: flair, limit: context.limit, altCredential: context.credential, visibility: context.visibility), let entities = result.0 {
      return (entities, result.1)
    }
    return nil
  }

  static func acceptsPosts(_ subreddit: Subreddit) -> Bool {
    !subreddit.isFeed && !(feedsAndSuch + ["mod", "friends"]).contains(subreddit.rawSubredditName.lowercased())
  }

  var titleFormatted: String {
    switch subreddit.id {
    case "home": "Home"
    case forYouKeyword: String(localized: "For You")
    case "popular": "Popular"
    case "all": "All"
    case savedKeyword: "Saved"
    default: "\(subFeedSettings.showPrefixOnFeedTitle ? "r/" : "")\(subreddit.rawSubredditName)"
    }
  }

  var body: some View {
    RedditListingFeed(feedId: subreddit.id, showSubInPosts: subreddit.isFeed, title: titleFormatted, theme: selectedTheme.postLinks.bg, fetch: caller, initialSorting: subreddit.id == forYouKeyword ? nil : subFeedSettings.preferredSort, disableSearch: subreddit.id == savedKeyword || subreddit.id == forYouKeyword, subreddit: subreddit, hideReadPosts: subreddit.id != savedKeyword, hideFilteredSubreddits: subreddit.isFeed && subreddit.id != savedKeyword, hideFilteredContent: subreddit.id != savedKeyword, extraActions: Self.acceptsPosts(subreddit) ? [.newPost { submitting = true }] : [], stateOwner: subreddit)
      .sheet(isPresented: $submitting) {
        SubmitPostSheet(subreddit: subreddit.rawSubredditName)
      }
  }
}
