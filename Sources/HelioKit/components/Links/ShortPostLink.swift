import Defaults
import SwiftUI

struct ShortPostLink: View {
  @Environment(\.nav) private var nav
  @Environment(\.navColumn) private var navColumn
  @Environment(\.windowMetrics) private var windowMetrics
  var noHPad = false
  var post: Post
  @Environment(\.useTheme) private var selectedTheme

  var body: some View {
    if let data = post.data {
      VStack(alignment: .leading) {
        Text("\(data.title)")
          .fontSize(18, .semibold)
        Text((data.selftext ?? "").inlineExcerpt).lineLimit(2)
          .fontSize(15).opacity(0.75)
        HStack {
          Badge(post: post, theme: selectedTheme.postLinks.theme.badge)
          Spacer()
          Tag(text: "r/\(data.subreddit)")
            .highPriorityGesture(TapGesture().onEnded {
              nav.to(.reddit(.subFeed(Subreddit(name: data.subreddit))), from: navColumn)
            })
        }
      }
      .padding(.horizontal, noHPad ? 0 : 16)
      .padding(.vertical, 14)
      .frame(maxWidth: .infinity, alignment: .leading)
      .themedListRowLikeBG()
      .mask(RR(20, Color.black))
      .readStyle(isRead: post.isRead, theme: selectedTheme.postLinks.theme)
      .onTapGesture {
        post.layoutIfNeeded(on: PostSurface(window: windowMetrics))
        nav.to(.reddit(.post(post)), from: navColumn)
      }
    }
  }
}
