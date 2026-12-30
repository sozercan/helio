import SwiftUI

struct CommunityStats: View {
  var subreddit: Subreddit
  @State var loading = true
  @Environment(\.screenAccount) private var account
  var body: some View {
    if let data = subreddit.data {
      HStack {
        DataBlock(icon: "person.3.fill", label: "Subscribers", value: "\(formatBigNumber(data.subscribers ?? 0))")
        DataBlock(icon: "app.connected.to.app.below.fill", label: "Online", value: loading ? "loading..." : "\(formatBigNumber(data.accounts_active ?? 0))")
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .fixedSize(horizontal: false, vertical: true)
      .onAppear {
        if loading {
          Task(priority: .userInitiated) {
            await subreddit.refreshSubreddit(account: account?.credential)
            loading = false
          }
        }
      }
    }
  }
}

struct SubredditInfoTab: View {
  var subreddit: Subreddit
  @Environment(\.readingPane) private var pane
  var body: some View {
    if let data = subreddit.data {
      if pane == .combined {
        CommunityStats(subreddit: subreddit)
      }
      VStack {
        Text("Description")
          .fontSize(20, .bold)
          .frame(maxWidth: .infinity, alignment: .leading)

        Text((data.public_description.isEmpty ? data.description ?? "" : data.public_description).inline)
          .frame(maxWidth: .infinity, alignment: .leading)
          .multilineTextAlignment(.leading)
      }
    }
  }
}
