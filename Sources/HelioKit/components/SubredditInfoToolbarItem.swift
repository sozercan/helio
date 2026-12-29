import SwiftUI

struct SubredditInfoToolbarItem: ToolbarContent {
  @Environment(\.nav) private var nav
  let subreddit: Subreddit
  let community: SubredditName
  let place: NavPlace

  var body: some ToolbarContent {
    ToolbarSpacer(.fixed, placement: .topBarTrailing)
    if #available(iOS 27.0, *) {
      item.visibilityPriority(.high)
    } else {
      item
    }
  }

  private var item: some ToolbarContent {
    ToolbarItem(placement: .topBarTrailing) {
      Button {
        nav.to(.subredditInfo(subreddit), from: place)
      } label: {
        SubredditIcon(subredditIconKit: subreddit.iconKit)
      }
      .accessibilityLabel("About r/\(subreddit.name ?? community)")
    }
  }
}
