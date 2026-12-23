import SwiftUI

struct MultiLink: View {
  @Environment(\.nav) private var nav
  @Environment(\.navPlace) private var navPlace
  @Environment(\.screenAccount) private var account
  var multi: Multi
  var selected = false

  private var subs: [Subreddit] {
    multi.data?.subreddits?.compactMap { sub in
      sub.data.map { Subreddit(data: $0) }
    } ?? []
  }

  var body: some View {
    Menu {
      ForEach(subs) { sub in
        if let data = sub.data {
          SubItemButton(data: data, action: { nav.selectFeed(.feed(sub)) })
        }
      }
      if multi.data?.can_edit == true || RedditAPI.canEditMulti(path: multi.data?.path, userName: account?.user?.name) {
        Section {
          Button("Edit Multireddit", systemImage: "pencil") {
            nav.to(.multiInfo(multi), from: navPlace)
          }
        }
      }
    } label: {
      VStack(spacing: 10) {
        if let imgLink = multi.data?.icon_url, let imgURL = URL(string: imgLink) {
          URLImage(url: imgURL)
            .scaledToFill()
            .frame(width: 72, height: 72)
            .mask(Circle())
            .overlay {
              if selected {
                Circle().strokeBorder(Color.accentColor, lineWidth: 2)
              }
            }
        }
        Text(multi.data?.display_name ?? "")
          .foregroundStyle(selected ? Color.accentColor : .primary)
          .fontSize(15, .medium)
      }
      .multilineTextAlignment(.center)
      .contentShape(Rectangle())
    } primaryAction: {
      nav.selectFeed(.multi(multi))
    }
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
