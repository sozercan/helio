import SwiftUI

struct SubscribeButton: View {
  @Environment(\.colorScheme) var colorScheme: ColorScheme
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
      HStack {
        Group {
          if loading {
            ProgressView()
              .padding(.trailing, isSmall ? 0 : 8)
              .colorScheme(subscribed ? .dark : colorScheme)

          } else {
            if subscribed {
              if isSmall {
                Image(systemName: "checkmark").padding(.horizontal, 5).accessibilityLabel("Subscribed")
              } else {
                Image(systemName: "checkmark.circle.fill").accessibilityHidden(true)
              }
            } else {
              if isSmall {
                Text("Subscribe")
              }
            }
          }
          let label = subscribed ? "Subscribed" : "Not subscribed"
          if !isSmall {
            Text(label)
              .id(label)
          }
        }
        .transition(.scaleAndBlur)
      }
      .contentTransition(.symbolEffect)
      .fontSize(isSmall ? 15 : 16, isSmall ? .medium : .semibold)
      .foregroundColor(subscribed ? .white : isSmall ? .accentColor : .primary)
      .padding(.horizontal, isSmall ? 10 : 16)
      .padding(.vertical, isSmall ? 0 : 12)
      .frame(minWidth: isSmall ? 56 : nil, minHeight: isSmall ? 28 : nil)
      .background(RR(16, subscribed ? .green : isSmall ? .clear : .secondary.opacity(0.2)))
      .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(isSmall ? Color.accentColor.opacity(subscribed ? 0 : 1.5) : .secondary.opacity(subscribed ? 0 : 0.2), lineWidth: 2))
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
