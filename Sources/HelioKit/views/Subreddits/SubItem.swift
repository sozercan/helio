import Defaults
import SwiftUI

struct SubItemButton: View, Equatable {
  static func == (lhs: SubItemButton, rhs: SubItemButton) -> Bool {
    lhs.data == rhs.data
  }

  var data: SubredditData
  var action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack {
        Text(data.display_name ?? "")
        SubredditIcon(subredditIconKit: data.subredditIconKit)
      }
    }
  }
}

struct SubItem: View, Equatable {
  static func == (lhs: SubItem, rhs: SubItem) -> Bool {
    lhs.sub == rhs.sub && lhs.membership == rhs.membership && lhs.isActive == rhs.isActive && lhs.inSidebar == rhs.inSidebar
  }

  var isActive: Bool
  var inSidebar: Bool
  var sub: Subreddit
  var membership: Membership
  var open: () -> Void
  @Environment(\.backgroundProminence) private var prominence
  @Environment(\.useTheme) private var theme
  @Environment(\.screenAccount) private var account

  func favoriteToggle() {
    sub.favoriteToggle(account: account?.credential)
  }

  var body: some View {
    let favorite = membership.favorite
    let name = sub.data?.display_name ?? sub.id
    HStack {
      if let data = sub.data {
        Label {
          Text(name)
        } icon: {
          SubredditIcon(subredditIconKit: data.subredditIconKit)
        }

        Spacer()

        Button(favorite ? "Remove from Favorites" : "Add to Favorites", systemImage: "star.fill", action: favoriteToggle)
          .labelStyle(.iconOnly)
          .buttonStyle(.borderless)
          .foregroundStyle(starColor(favorite: favorite))
          .accessibilityHidden(true)

        if !inSidebar {
          Image(systemName: "chevron.right")
            .fontSize(14, .semibold)
            .opacity(0.35)
            .foregroundStyle(.primary)
        }
      } else {
        Text("Error")
      }
    }
    .contentShape(Rectangle())
    .listRowBackground(inSidebar ? nil : ThemedForegroundBG(theme: theme.lists.foreground, active: isActive))
    .contextMenu {
      if sub.data != nil {
        Button("Open", systemImage: "arrow.forward", action: open)
        OpenInNewWindowButton(route: .feed(Feed(named: name)))
        Button(favorite ? "Remove from Favorites" : "Add to Favorites", systemImage: favorite ? "star.slash" : "star", action: favoriteToggle)
        Button("Share", systemImage: "square.and.arrow.up") {
          ShareUtils.shareItem(item: "https://reddit.com/r/\(name)")
        }
        Divider()
        if membership.subscribed {
          Button("Unsubscribe", systemImage: "minus.circle", role: .destructive) {
            sub.subscribeToggle(optimistic: true, account: account?.credential)
          }
        } else {
          Button("Subscribe", systemImage: "plus.circle") {
            sub.subscribeToggle(optimistic: true, account: account?.credential)
          }
        }
      }
    }
    .accessibilityValue(favorite && sub.data != nil ? "Favorite" : "")
    .accessibilityActions {
      if sub.data != nil {
        Button(favorite ? "Remove from Favorites" : "Add to Favorites", action: favoriteToggle)
      }
    }
  }

  private func starColor(favorite: Bool) -> Color {
    if prominence == .increased {
      favorite ? .white : .white.opacity(0.4)
    } else {
      favorite ? .accentColor : .gray.opacity(0.3)
    }
  }
}
