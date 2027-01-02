import SwiftUI

struct SubscribeButton: View {
  @Environment(\.useTheme) private var theme
  @FetchRequest private var subs: FetchedResults<CachedSub>
  var subreddit: Subreddit
  var isSmall: Bool = false
  @State var loading = false
  @GestureState var pressing = false
  @Environment(\.screenAccount) private var account

  init(subreddit: Subreddit, isSmall: Bool = false) {
    self.subreddit = subreddit
    self.isSmall = isSmall
    _subs = CachedSub.rows(fullname: subreddit.data?.name)
  }

  var body: some View {
    let subscribed = subs.membership(fullname: subreddit.data?.name, credentialID: account?.id).subscribed
    if let _ = subreddit.data {
      HStack(spacing: 6) {
        Group {
          if loading {
            ProgressView()
              .controlSize(.small)
              .tint(subscribed ? .secondary : theme.general.onAccentColor())
          } else if subscribed {
            Image(systemName: "checkmark")
              .accessibilityLabel("Subscribed")
              .accessibilityHidden(!isSmall)
          }
          if !isSmall {
            let label: LocalizedStringKey = subscribed ? "Subscribed" : "Subscribe"
            Text(label)
              .id(subscribed)
          } else if !subscribed, !loading {
            Text("Subscribe")
          }
        }
        .transition(.scaleAndBlur)
      }
      .contentTransition(.symbolEffect)
      .fontSize(isSmall ? 15 : 16, isSmall ? .medium : .semibold)
      .foregroundStyle(subscribed ? Color.secondaryText : theme.general.onAccentColor())
      .padding(.horizontal, isSmall ? 12 : 20)
      .padding(.vertical, isSmall ? 0 : 12)
      .frame(minWidth: isSmall ? 56 : nil, minHeight: isSmall ? 28 : nil)
      .background(subscribed ? Color(uiColor: .tertiarySystemFill) : theme.general.accentColor(), in: Capsule())
      .brightness(pressing ? -0.1 : 0)
      .contentShape(Rectangle())
      .onTapGesture { toggle() }
      .simultaneousGesture(
        LongPressGesture(minimumDuration: 1)
          .updating($pressing, body: { val, state, transaction in
            transaction.animation = .default
            state = val
          }),
      )
      .accessibleButton(toggle)
    }
  }

  private func toggle() {
    guard !loading, let account else { return }
    withAnimation(spring) {
      loading = true
    }
    doThisAfter(0.3) {
      subreddit.subscribeToggle(account: account.credential) {
        withAnimation(spring) {
          loading = false
        }
      }
    }
  }
}
