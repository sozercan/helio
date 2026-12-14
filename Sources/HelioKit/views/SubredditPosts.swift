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
    guard sorting != nil || Self.unsortedFeedIDs.contains(subreddit.id) else { return nil }
    if let result = await subreddit.fetchPosts(sort: sorting ?? .best, after: lastElementId, searchText: searchQuery, contentWidth: context.contentWidth, flair: flair, limit: context.limit, altCredential: context.credential, visibility: context.visibility), let entities = result.0 {
      return (entities, result.1)
    }
    return nil
  }

  static let unsortedFeedIDs: Set = [forYouKeyword, discoverKeyword]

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
    case discoverKeyword: String(localized: "Discover")
    default: "\(subFeedSettings.showPrefixOnFeedTitle ? "r/" : "")\(subreddit.rawSubredditName)"
    }
  }

  var body: some View {
    RedditListingFeed(feedId: subreddit.id, showSubInPosts: subreddit.isFeed, title: titleFormatted, theme: selectedTheme.postLinks.bg, fetch: caller, initialSorting: Self.unsortedFeedIDs.contains(subreddit.id) ? nil : subFeedSettings.preferredSort, disableSearch: subreddit.id == savedKeyword || Self.unsortedFeedIDs.contains(subreddit.id), subreddit: subreddit, hideReadPosts: subreddit.id != savedKeyword, hideFilteredSubreddits: subreddit.isFeed && subreddit.id != savedKeyword, hideFilteredContent: subreddit.id != savedKeyword, extraActions: Self.acceptsPosts(subreddit) ? [.newPost { submitting = true }] : [], stateOwner: subreddit)
      .sheet(isPresented: $submitting) {
        SubmitPostSheet(subreddit: subreddit.rawSubredditName)
      }
  }
}
